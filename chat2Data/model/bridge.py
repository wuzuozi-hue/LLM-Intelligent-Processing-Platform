"""Ollama /api/chat adapter for Chat2Data's two-stage C++ analysis protocol."""
import json
import re
import os
from pathlib import Path
from urllib import request
import time
from contextvars import ContextVar

emit_delta = ContextVar("emit_delta",default=None)
cancelled = ContextVar("cancelled",default=None)
deadline = ContextVar("deadline",default=None)
usage = ContextVar("usage",default=None)

def remaining():
    if cancelled.get() and cancelled.get().is_set():
        raise InterruptedError("cancelled")
    left=deadline.get()
    if left is None:
        return 90
    if left<=time.monotonic():
        raise TimeoutError("inference deadline")
    return min(90,left-time.monotonic())

def count_usage(event):
    if usage.get() is None:
        return
    n=event.get("usage") or {}
    usage.get()[0]+=int(n.get("total_tokens",0) or 0)
    if event.get("stop"):
        usage.get()[0]+=int(event.get("tokens_evaluated",0))+int(event.get("tokens_predicted",0))


LAB = Path(os.environ.get('LOCALAPPDATA',Path.home() / '.local' / 'share')) / 'Chat2DataLab'
CLOUD = 'deepseek-flash'
LOCAL = 'qwen3:4b'
TYPES = {'柱状图':'ColumnChart','条形图':'BarChart','饼图':'PieChart','折线图':'LineChart','表格':'Table'}
OPS = {'SUM':'合计','AVG':'均值','COUNT':'数量','MAX':'最大值','MIN':'最小值'}


def infer(model, instruction, content, structured=True):
    body = dict(model=model, temperature=0, max_tokens=512, stream=False,
                messages=[dict(role='system', content=instruction), dict(role='user', content=content)])
    headers = {'Content-Type':'application/json'}
    if model == CLOUD:
        url = 'https://api.deepseek.com/chat/completions'
        headers['Authorization'] = 'Bearer ' + os.environ['CHAT2DATA_DEEPSEEK_KEY']
        body['thinking'] = {'type':'disabled'}
        if structured:
            body['response_format'] = {'type':'json_object'}
    elif model == LOCAL:
        url = 'http://127.0.0.1:11542/completion'
        content = content.replace('<|','').replace('|>','')
        prompt = (f'<|im_start|>system\n{instruction}<|im_end|>\n'
                  f'<|im_start|>user\n{content}<|im_end|>\n'
                  '<|im_start|>assistant\n<think>\n\n</think>\n\n')
        body = dict(prompt=prompt,temperature=0,n_predict=512,stop=['<|im_end|>'])
        if structured:
            body['json_schema'] = {'type':'object'}
    else:
        raise ValueError('model')
    # Never expose a partially validated tool call. Plain chat streams directly.
    stream = emit_delta.get() if not structured else None
    if stream:
        body['stream']=True
        if model==CLOUD:
            body['stream_options']={'include_usage':True}
    req = request.Request(url,json.dumps(body,ensure_ascii=False).encode(),headers)
    with request.urlopen(req,timeout=remaining()) as resp:
        if not stream:
            out=json.load(resp)
            count_usage(out)
            message=out['content'] if model==LOCAL else out['choices'][0]['message']['content']
        else:
            parts=[]
            finished=False
            for raw in resp:
                remaining()
                if not raw.startswith(b'data:'):
                    continue
                line=raw[5:].strip()
                if line==b'[DONE]':
                    finished=True
                    break
                event=json.loads(line)
                count_usage(event)
                if 'error' in event:
                    raise ValueError('model response')
                if model==LOCAL:
                    text=event.get('content','')
                    finished=bool(event.get('stop'))
                else:
                    choices=event.get('choices',[])
                    text=(choices[0].get('delta',{}).get('content') or '') if choices else ''
                if text:
                    delta=clean(text)
                    parts.append(delta)
                    stream(delta)
                if finished:
                    break
            if not finished:
                raise EOFError('model stream incomplete')
            return ''.join(parts)
    return json.loads(message) if structured else message


def clean(value):
    return re.sub(r'[<>&\x00-\x1f]', ' ', str(value))[:600]


def identifier(value):
    if not re.fullmatch(r'[\w .()（）%-]{1,128}',value):
        raise ValueError('identifier')
    return chr(96) + value + chr(96)


COMPARISONS = {
    '大于等于':'>=', '小于等于':'<=', '不低于':'>=', '不少于':'>=', '至少':'>=',
    '不超过':'<=', '不高于':'<=', '至多':'<=', '大于':'>', '超过':'>', '高于':'>',
    '小于':'<', '低于':'<', '少于':'<', '等于':'=', '>=':'>=', '<=':'<=',
    '>':'>', '<':'<', '=':'=', '≥':'>=', '≤':'<='
}
COMPARISON = re.compile('|'.join(map(re.escape,COMPARISONS)))
NUMBER = r'-?[0-9]{1,18}(?:\.[0-9]{1,10})?'


def condition(question):
    matches = list(COMPARISON.finditer(question))
    if not matches:
        if re.search('只统计|只看|仅统计|筛选|排除|过滤|介于|以上|以下',question):
            raise ValueError('missing comparison')
        return None
    if len(matches)!=1 or re.search(r'不等于|不大于|不小于|!=|或者|并且|且|同时满足|排除',question):
        raise ValueError('unsupported comparison')
    match = matches[0]
    operator = COMPARISONS[match.group()]
    rest = question[match.end():].strip()
    end = r'(?=的|[，,。？?]|$)'
    value = re.match('('+NUMBER+r')\s*元?\s*'+end, rest)
    if value:
        return operator, value[1]
    if operator == '=':
        value = re.match(r'([A-Za-z_一-鿿][\w-]{0,39}?)\s*'+end,rest)
        if value:
            return operator, "'"+value[1]+"'"
    raise ValueError('unsupported value')


def query(plan,tables,comparison=None):
    name = plan['table']
    if name not in tables:
        raise ValueError('table')
    columns = tables[name]
    group, field, op = plan.get('group',''), plan.get('field',''), plan['op'].upper()
    if any(not isinstance(v,str) or len(v)>160 for k,v in plan.items() if k!='limit'):
        raise ValueError('plan field')
    if not isinstance(plan.get('limit',100),int) or isinstance(plan.get('limit'),bool):
        raise ValueError('limit')
    if set(plan) - {'table','group','field','op','order','limit','type'}:
        raise ValueError('unsupported condition')
    if op not in OPS or (group and group not in columns) or (op!='COUNT' and field not in columns):
        raise ValueError('column or operation')
    metric = '*' if op=='COUNT' else identifier(field)
    order = {'asc':'2 ASC','desc':'2 DESC','升序':'2 ASC','降序':'2 DESC','分组':'1 ASC'}[plan.get('order','降序').lower()]
    n = min(100,max(1,int(plan.get('limit',100))))
    label = OPS[op] if op=='COUNT' else field+OPS[op]
    start = identifier(group) if group else "'全部' AS "+identifier('范围')
    sql = f"SELECT {start}, {op}({metric}) AS {identifier(label)} FROM {identifier(name)}"
    if comparison:
        column, operator, literal = comparison
        if column not in columns or operator not in COMPARISONS.values():
            raise ValueError('filter column or operator')
        if not re.fullmatch(NUMBER,literal) and not (operator=='=' and re.fullmatch(r"'[\w-]{1,40}'",literal)):
            raise ValueError('literal')
        sql += f" WHERE {identifier(column)} {operator} {literal}"
    if group:
        sql += f" GROUP BY {identifier(group)} ORDER BY {order} LIMIT {n}"
    return sql, (group or '全部')+' · '+label


def schema_signature(tables):
    import hashlib
    return hashlib.sha256(json.dumps(tables,ensure_ascii=False).encode()).hexdigest()


def recent_plans(messages):
    states=[]
    for m in reversed(messages):
        if m.get('role')!='assistant':
            continue
        match=re.search(r'<PLAN_STATE>(.{1,2000}?)</PLAN_STATE>',m.get('content',''))
        if not match:
            continue
        try:
            state=json.loads(match[1])
            if isinstance(state,dict) and isinstance(state.get('plan'),dict):
                states.append(state)
        except ValueError:
            continue
        if len(states)>=3:
            break
    return states[::-1]


def analyze(model,prompt,history):
    schema = prompt.split('表结构信息',1)[1].split('数据表名',1)[0]
    tables = {}
    for block in schema.split('Table: ')[1:]:
        lines = block.strip().splitlines()
        tables[lines[0].strip()] = [re.split(r'\s+(?:varchar|decimal|char|int|bigint|text|real|date|float|double|numeric|timestamp|integer|datetime)\b',line.strip(),flags=re.I)[0] for line in lines[1:] if line.strip()]
    if not tables:
        raise ValueError('schema')
    question = prompt.split('## 当前任务',1)[-1].split('用户问题:',1)[-1].strip()
    instruction = """你是数据分析规划器。只输出一个JSON对象。按问题选择一个表、分组字段和指标字段，必须使用给定的精确原名，中文问题可对应英文列。不要输出SQL。
字段 table 是表的编号（例如 t1），group 是分组列名（全表统计用空字符串），field 是指标列名（计数用空字符串），op 只能为 SUM/AVG/COUNT/MAX/MIN，order 只能为 升序/降序/分组（默认降序，时间趋势用分组），limit 默认100。金额、销售额默认求和。问排名最高或最低的一个分组时，group 选择相应类别字段，按汇总值排序，limit 取 1。例如问销售额最高的地区，必须按地区分组并按 SUM 降序取第一名。不要把行号作为指标。无法用单表聚合回答或要求修改时只返回 {"unsupported":true}。"""
    hint = '请使用一个明确的筛选条件，例如“金额大于80的订单，按城市汇总金额”。'
    try:
        comparison = condition(question.replace('取消筛选',''))
    except ValueError:
        return hint
    if comparison:
        instruction += '本次需要先筛选订单再聚合。JSON 必须额外包含 filterColumn，值为比较条件左边对应的列名，例如金额大于80时填金额对应的原始列名。无需返回比较符或比较值。'
    aliases = {'t'+str(i):name for i,name in enumerate(tables,1)}
    previous=history[-1] if history and isinstance(history[-1],dict) else {}
    follow=bool(re.match(r'^(那|再|继续|改成|换成|改为|刚才|上面|同样|按之前)',question))
    carry=previous.get('plan',{}) if follow else {}
    if carry and previous.get('schema')!=schema_signature(tables):
        return '数据表已切换，请重新说明统计条件。'
    old_filter=previous.get('filter') if carry else None
    inherit_filter=not comparison and old_filter and not re.search('取消筛选|全部订单|去掉条件',question)
    if inherit_filter:
        comparison=tuple(old_filter[1:])
    if len(question)>1500 or len(schema)>16000:
        return '请缩小表范围或缩短问题。'
    inputs = dict(tables={k:tables[v] for k,v in aliases.items()},question=question,
                  previous=history[-3:] if follow else [],defaults=carry)
    instruction+='\n工具调用协议：只输出一个 JSON，可调用 {"tool":"schema","table":"t1"} 核对列，或 {"tool":"aggregate","args":{...}} 执行统计。也可直接输出统计参数。追问沿用 defaults。'
    # Bounded tool loop. Only schema inspection and aggregate planning are allowed.
    for step in range(3):
        remaining()
        try:
            action=infer(model,instruction,json.dumps(inputs,ensure_ascii=False))
            if not isinstance(action,dict):
                raise ValueError("object")
            if action.get('unsupported'):
                return '仅支持单表只读统计，请缩小问题范围。'
            tool=action.get('tool','aggregate')
            if tool=='schema':
                key=action['table']
                inputs['observation']=dict(table=key,columns=inputs['tables'][key])
                continue
            if tool!='aggregate':
                raise ValueError('tool')
            args=action['args'] if 'tool' in action else action
            if not isinstance(args,dict):
                raise ValueError('args')
            plan={**carry,**args}
            name=aliases[plan['table']]
            if not isinstance(plan.get('op'),str):
                raise ValueError('op')
            if plan['op'].upper()=='COUNT':
                plan['field']=''
            if comparison:
                column=plan.pop('filterColumn',None)
                if inherit_filter:
                    column=old_filter[0]
                if column not in tables[name]:
                    raise ValueError('filterColumn')
                selected=(column,*comparison)
            else:
                selected=None
            if carry and plan['table']!=carry['table']:
                return '追问涉及另一张表，请完整描述新问题。'
            sql,title=query(dict(plan,table=name),tables,selected)
            plan.pop('type',None)
            state=dict(schema=schema_signature(tables),plan=plan,filter=selected)
            break
        except (ValueError,KeyError,TypeError,OverflowError) as exc:
            inputs['observation']={'error':str(exc)[:80] if isinstance(exc,ValueError) else 'Invalid tool arguments',
                                   'retry':'核对表编号、分组列、指标列及筛选条件。'}
    else:
        return hint
    saved=json.dumps(state,ensure_ascii=False,separators=(',',':'))
    return (f'<TITLE_START>{title}<TITLE_END>\n<TASKS_START>\n1. 确认分组与指标\n2. 查询数据并绘图\n<TASKS_END>\n'
            f'<ANALYSIS_START>按{title}执行只读统计。<ANALYSIS_END>\n<SQL_START>{sql}<SQL_END><PLAN_STATE>{saved}</PLAN_STATE>')


def summarize(model,prompt):
    question = prompt.split('用户提出了以下分析问题',1)[-1].split('## SQL查询结果',1)[0].strip()
    result = json.loads(prompt.split('## SQL查询结果',1)[1].split('## 输出要求',1)[0].strip())
    if 'error' in result:
        raise ValueError('database')
    if not result.get('rows'):
        return json.dumps(dict(summary='查询没有返回数据。',chartType='Table',chartConfig={}),ensure_ascii=False)
    data = json.dumps(dict(question=question,result=result),ensure_ascii=False)
    if len(data)>12000:
        return json.dumps(dict(summary='结果较长，请查看表格或缩小查询范围。',chartType='Table',chartConfig={}),ensure_ascii=False)
    report = infer(model,'只输出JSON对象，title为简短中文图标题，summary用一至两句中文根据数据概括结果，不猜测原因，chart为柱状图、条形图、折线图、饼图、表格之一。严格遵守用户指定图形，默认柱状图。',data)
    chart = next((v for k,v in TYPES.items() if k in question),TYPES.get(report.get('chart'),'ColumnChart'))
    return json.dumps(dict(summary=clean(report['summary']),chartType=chart,
        chartConfig=dict(title=clean(report['title']),xAxis=0,yAxis=1),
        taskStatus=[dict(taskId=i,description=t,status='completed') for i,t in enumerate(['确认分组与指标','查询数据并绘图'],1)],
        keyFindings=[]),ensure_ascii=False)


def answer(body):
    model = body['model']
    messages = body['messages']
    prompt = messages[-1]['content']
    if '## SQL查询结果' in prompt and '## 输出要求' in prompt:
        return summarize(model,prompt)
    if '表结构信息' in prompt and '## 当前任务' in prompt:
        history = recent_plans(messages[:-1])
        return analyze(model,prompt,history)
    return clean(infer(model,'用中文简明回答，不输出HTML。',prompt,False))
