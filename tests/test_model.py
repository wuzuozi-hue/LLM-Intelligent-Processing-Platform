"""Offline checks. Do not contact any paid endpoint."""
import io
import json
import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'chat2Data/model'))
import bridge

SCHEMA = '表结构信息\nTable: orders_abc-123\nid int\ncity text\namount bigint\n数据表名\n样例数据\nprivate_cell\n## 当前任务\n用户问题:按城市汇总金额'
PLAN = dict(table='t1',group='city',field='amount',op='SUM',order='降序',limit=10)


class AdapterTest(unittest.TestCase):
    def test_planner(self):
        with patch.object(bridge,'infer',return_value=PLAN.copy()):
            text=bridge.analyze(bridge.LOCAL,SCHEMA,[])
        self.assertIn('SUM(`amount`)',text)
        self.assertIn('FROM `orders_abc-123` GROUP BY `city` ORDER BY 2 DESC LIMIT 10',text)

    def test_order_totals(self):
        import sqlite3
        from contextlib import closing
        with closing(sqlite3.connect(':memory:')) as db:
            db.execute('CREATE TABLE t1 (city TEXT, amount INTEGER)')
            db.executemany('INSERT INTO t1 VALUES (?,?)',
                           [('杭州',120),('上海',90),('杭州',80),('上海',0)])
            for op,comparison,expected in [
                    ('SUM',None,[('杭州',200),('上海',90)]),
                    ('AVG',None,[('杭州',100),('上海',45)]),
                    ('SUM',('amount','>','80'),[('杭州',120),('上海',90)])]:
                sql,_ = bridge.query(dict(PLAN,op=op),{'t1':['city','amount']},comparison)
                self.assertEqual(db.execute(sql).fetchall(),expected)

    def test_limits(self):
        schema={'t1':['city','amount']}
        for changes in [dict(op='UPDATE'),dict(table='other'),dict(group='other'),
                        dict(field='absent'),dict(where='unhandled')]:
            with self.assertRaises(ValueError):
                bridge.query({**PLAN,**changes},schema)
        self.assertTrue(bridge.query(dict(PLAN,limit=6000),schema)[0].endswith('LIMIT 100'))

    def test_filter(self):
        for question, column, expected in [
                ('金额大于80元的订单，按城市汇总','amount','> 80'),
                ('金额不低于80.5的订单','amount','>= 80.5'),
                ('城市等于杭州的订单','city',"= '杭州'")]:
            with patch.object(bridge,'infer',return_value=dict(PLAN,filterColumn=column)):
                self.assertIn('WHERE '+bridge.identifier(column)+' '+expected+' GROUP BY',
                              bridge.analyze(bridge.LOCAL,SCHEMA+question,[]))

    def test_reject_unsafe_or_missing_filters(self):
        for question in ['金额大于80且小于100','只统计杭州','金额大于80万元','城市等于甲\' OR 1=1']:
            with self.assertRaises(ValueError):
                bridge.condition(question)
        for comparison in [('unknown','>','3'),('amount','OR','1'),('city','=',"'A' OR 'B'")]:
            with self.assertRaises(ValueError):
                bridge.query(PLAN,{'t1':['amount','city']},comparison)
        with patch.object(bridge,'infer',return_value=PLAN.copy()):
            self.assertNotIn('SQL_START',bridge.analyze(bridge.LOCAL,SCHEMA+'金额超过50',[]))

    def test_deepseek_request(self):
        reply={'choices':[{'message':{'content':json.dumps(PLAN)}}]}
        with patch.dict(os.environ,CHAT2DATA_DEEPSEEK_KEY='test-only'), patch.object(
                bridge.request,'urlopen',return_value=io.BytesIO(json.dumps(reply).encode())) as send:
            bridge.analyze(bridge.CLOUD,SCHEMA,[])
        req=send.call_args.args[0]
        self.assertEqual(req.full_url,'https://api.deepseek.com/chat/completions')
        payload=json.loads(req.data)
        self.assertEqual(payload['model'],'deepseek-flash')
        self.assertEqual(payload['response_format']['type'],'json_object')
        self.assertNotIn(b'private_cell',req.data)
        self.assertNotIn(b'orders_abc-123',req.data)
        self.assertNotIn(b'test-only',req.data)

    def test_chart_source(self):
        prompt='用户提出了以下分析问题：按城市生成饼图## SQL查询结果{"rows":[["甲",4]]}## 输出要求'
        with patch.object(bridge,'infer',return_value={'summary':'甲为4','chart':'柱状图','title':'城市','data':[] }):
            result=json.loads(bridge.summarize(bridge.LOCAL,prompt))
        self.assertEqual(result['chartType'],'PieChart')
        self.assertNotIn('data',result)


if __name__=='__main__':
    unittest.main()
