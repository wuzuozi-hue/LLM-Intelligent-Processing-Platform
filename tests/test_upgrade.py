import io, json, sqlite3, sys, threading, time, unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"chat2Data/model"))
import bridge
from test_model import SCHEMA, PLAN

class Upgrade(unittest.TestCase):
    def test_tools_and_repair(self):
        calls=[dict(tool="schema",table="t1"),dict(PLAN,field='unexpected'),
               dict(tool="aggregate",args=PLAN)]
        with patch.object(bridge,'infer',side_effect=calls) as model:
            reply=bridge.analyze(bridge.LOCAL,SCHEMA,[])
            self.assertIn("SUM(",reply)
            self.assertEqual(model.call_count,3)
            self.assertIn("columns",model.call_args_list[1].args[2])

    def test_bounded_steps(self):
        with patch.object(bridge,'infer',return_value=dict(tool='mail')) as model:
            self.assertNotIn("SQL_START",bridge.analyze(bridge.LOCAL,SCHEMA,[]))
            self.assertEqual(model.call_count,3)

    def test_memory(self):
        with patch.object(bridge,'infer',side_effect=[dict(PLAN,filterColumn='amount'),dict(op="AVG")]):
            first=bridge.analyze(bridge.LOCAL,SCHEMA+'金额大于80',[])
            history=bridge.recent_plans([dict(role='assistant',content=first)])
            prompt=SCHEMA.replace('按城市汇总金额','那平均值呢')
            second=bridge.analyze(bridge.LOCAL,prompt,history)
            self.assertIn('AVG(',second)
            self.assertIn('WHERE '+bridge.identifier("amount")+' > 80',second)
            self.assertNotIn('SQL_START',bridge.analyze(bridge.LOCAL,prompt.replace('orders','other'),history))
            self.assertEqual(bridge.recent_plans([dict(role='user',content=first)]),[])

    def test_change_filter(self):
        with patch.object(bridge,'infer',return_value=dict(PLAN,filterColumn='amount')):
            first=bridge.analyze(bridge.LOCAL,SCHEMA+'金额大于80',[])
        history=bridge.recent_plans([dict(role='assistant',content=first)])
        prompt=SCHEMA.replace('按城市汇总金额','那取消筛选')
        with patch.object(bridge,'infer',return_value=dict(op='AVG')):
            reply=bridge.analyze(bridge.LOCAL,prompt,history)
            self.assertIn('AVG(',reply)
            self.assertNotIn('WHERE',reply)
            change=prompt.replace('取消筛选','数量大于3')
            self.assertNotIn('SQL_START',bridge.analyze(bridge.LOCAL,change,history))

    def test_stream(self):
        out=[]
        token=bridge.emit_delta.set(out.append)
        try:
            stream=io.BytesIO(b'data: {"content":"a"}\n\ndata: {"content":"b","stop":true}\n')
            with patch.object(bridge.request,'urlopen',return_value=stream):
                self.assertEqual(bridge.infer(bridge.LOCAL,'','',False),'ab')
            self.assertEqual(out,['a','b'])
            with patch.object(bridge.request,'urlopen',return_value=io.BytesIO(b'')):
                with self.assertRaises(EOFError):
                    bridge.infer(bridge.LOCAL,'','',False)
        finally:
            bridge.emit_delta.reset(token)

    def test_deadline(self):
        token=bridge.deadline.set(time.monotonic()-1)
        try:
            with self.assertRaises(TimeoutError):
                bridge.infer(bridge.LOCAL,'','')
        finally:
            bridge.deadline.reset(token)

    def test_cancel(self):
        event=threading.Event()
        event.set()
        token=bridge.cancelled.set(event)
        try:
            with self.assertRaises(InterruptedError):
                bridge.infer(bridge.LOCAL,'','')
        finally:
            bridge.cancelled.reset(token)

    def test_large_report(self):
        prompt='用户提出了以下分析问题：x## SQL查询结果'+json.dumps({'rows':[['a'*13000]]})+'## 输出要求'
        with patch.object(bridge,'infer') as model:
            self.assertEqual(json.loads(bridge.summarize(bridge.LOCAL,prompt))['chartType'],'Table')
            model.assert_not_called()


if __name__=='__main__':
    unittest.main()
