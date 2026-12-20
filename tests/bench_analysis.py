"""Benchmark actual generated SQL locally, never send customer data to a model."""
import argparse, concurrent.futures, statistics, time, json, sqlite3, sys, threading
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'chat2Data/model'))
from bridge import query

data=threading.local()

def setup():
    data.db=sqlite3.connect(':memory:')
    data.db.execute('create table orders(city text,amount int)')
    data.db.executemany('insert into orders values(?,?)',[('杭州',120),('杭州',80),('上海',90),('上海',0)]*2500)
    data.db.commit()


def measure(i):
    start=time.perf_counter()
    sql,_=query(dict(op='SUM',table='orders',group='city',field='amount'),
                {'orders':['city','amount']},('amount','>','80') if i%2 else None)
    rows=data.db.execute(sql).fetchall()
    if rows!=[('杭州',300000 if i%2 else 500000),('上海',225000)]:
        raise RuntimeError('wrong rows')
    return (time.perf_counter()-start)*1000


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--workers',type=int,default=4)
    p.add_argument('--requests',type=int,default=200)
    a=p.parse_args()
    with concurrent.futures.ThreadPoolExecutor(max_workers=a.workers,initializer=setup) as pool:
        list(pool.map(measure,range(a.workers*4)))
        t=time.perf_counter()
        samples=list(pool.map(measure,range(a.requests)))
        seconds=time.perf_counter()-t
    quantiles=statistics.quantiles(samples,n=100,method='inclusive')
    print(json.dumps(dict(workers=a.workers,requests=a.requests,rows=10000,
                          qps=round(len(samples)/seconds,1),p95_ms=round(quantiles[94],2),
                          p99_ms=round(quantiles[98],2))))
