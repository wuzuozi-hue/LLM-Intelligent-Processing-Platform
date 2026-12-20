"""Bounded SSH multiplexing and aggregate-only metrics. Never log prompts."""
import json
import os
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler,HTTPServer
import bridge

metrics=dict(requests_total=0,failures_total=0,active=0,cancelled_total=0,
             seconds_sum=0.0,ttft_seconds_sum=0.0,first_chunks_total=0,tokens_total=0)
lock=threading.Lock()


def bump(**values):
    with lock:
        for name,value in values.items():
            metrics[name]+=value


class Metrics(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path!='/metrics':
            return self.send_error(404)
        with lock:
            data=''.join(f'analysis_{k} {v}\n' for k,v in metrics.items()).encode()
        self.send_response(200)
        self.send_header('Content-Type','text/plain; version=0.0.4')
        self.send_header('Content-Length',str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def serve(source,sink,mode):
    outgoing=threading.Lock()
    active={}
    guard=threading.Lock()

    def run(key,body,stop):
        start=time.monotonic()
        seen=False
        def emit(text='',done=False):
            nonlocal seen
            if stop.is_set():
                return
            if text and not seen:
                bump(first_chunks_total=1,ttft_seconds_sum=time.monotonic()-start)
                seen=True
            with outgoing:
                sink.write(json.dumps(dict(id=key,text=text,done=done))+'\n')
                sink.flush()

        bump(requests_total=1,active=1)
        bridge.emit_delta.set(emit)
        bridge.cancelled.set(stop)
        bridge.deadline.set(start+90)
        bridge.usage.set([0])
        try:
            if body['model']!=mode:
                raise ValueError('model mismatch')
            text=bridge.answer(body)
            if not seen:
                emit(text)
        except Exception as exc:
            if not stop.is_set():
                bump(failures_total=1)
                print('analysis failed',type(exc).__name__,flush=True)
                emit('分析未完成，请核对模型连接与查询条件。')
        finally:
            with guard:
                active.pop(key,None)
            bump(active=-1,seconds_sum=time.monotonic()-start,
                 cancelled_total=int(stop.is_set()),tokens_total=bridge.usage.get()[0])
            emit(done=True)

    server=None
    try:
        port=int(os.environ.get('CHAT2DATA_METRICS_PORT','11545'))
        if port:
            server=HTTPServer(('127.0.0.1',port),Metrics)
            threading.Thread(target=server.serve_forever,daemon=True).start()
    except OSError:
        print('metrics port unavailable',flush=True)
    with ThreadPoolExecutor(max_workers=6) as pool:
        for line in source:
            if line.strip()=='READY':
                print('READY',flush=True)
                continue
            msg=json.loads(line)
            key=msg['id']
            with guard:
                if msg.get('cancel'):
                    if key in active:
                        active[key].set()
                    continue
                if len(active)>=6:
                    with outgoing:
                        sink.write(json.dumps(dict(id=key,text='busy',done=True))+'\n')
                        sink.flush()
                    continue
                active[key]=threading.Event()
                pool.submit(run,key,msg['body'],active[key])
        with guard:
            for stop in active.values():
                stop.set()
    if server:
        server.shutdown()
        server.server_close()
