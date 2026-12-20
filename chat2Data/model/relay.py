"""Guest bridge: route each SSH response to its own HTTP stream."""
import json
import queue
import select
import socket
import sys
import threading
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

lock=threading.Lock()
output=threading.Lock()
pending={}
slots=threading.BoundedSemaphore(6)


def send(data):
    with output:
        print(json.dumps(data,ensure_ascii=True),flush=True)


def route():
    for line in sys.stdin:
        event=json.loads(line)
        with lock:
            inbox=pending.get(event['id'])
        if inbox is not None:
            inbox.put(event)
    server.shutdown()


class Relay(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'

    def chunk(self,obj):
        payload=(json.dumps(obj,ensure_ascii=False)+'\n').encode()
        self.wfile.write(('%x\r\n'%len(payload)).encode()+payload+b'\r\n')

    def do_POST(self):
        self.close_connection=True
        self.connection.settimeout(15)
        try:
            size=int(self.headers.get('Content-Length','0'))
            if self.path!='/api/chat' or not 0<size<=4000000:
                return self.send_error(400)
            body=json.loads(self.rfile.read(size))
            if not isinstance(body,dict) or not body.get('messages'):
                return self.send_error(400)
        except (ValueError,OSError):
            return self.send_error(400)
        if not slots.acquire(False):
            return self.send_error(429)
        key=uuid.uuid4().hex
        inbox=queue.Queue()
        with lock:
            pending[key]=inbox
        try:
            send(dict(id=key,body=body))
            self.send_response(200)
            self.send_header('Content-Type','application/x-ndjson')
            self.send_header('Transfer-Encoding','chunked')
            self.send_header('Connection','close')
            self.end_headers()
            while True:
                try:
                    event=inbox.get(timeout=0.5)
                except queue.Empty:
                    if select.select([self.connection],[],[],0)[0] and not self.connection.recv(1,socket.MSG_PEEK):
                        break
                    continue
                if event.get('text'):
                    self.chunk(dict(message=dict(role='assistant',content=event['text'].replace('\n',' ')),done=False))
                if event.get('done'):
                    self.chunk(dict(done=True))
                    self.wfile.write(b'0\r\n\r\n')
                    return
        except OSError:
            pass
        finally:
            with lock:
                pending.pop(key,None)
            slots.release()
            send(dict(id=key,cancel=True))


if __name__=='__main__':
    server=ThreadingHTTPServer((sys.argv[1],11544),Relay)
    print('READY',flush=True)
    threading.Thread(target=route,daemon=True).start()
    server.serve_forever()
