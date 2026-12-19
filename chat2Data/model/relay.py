"""Run in the lab guest under SSH; only expose the C++ SDK endpoint on docker0."""
import json
import sys
import select
from http.server import BaseHTTPRequestHandler, HTTPServer


class Relay(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def chunk(self, obj):
        payload = (json.dumps(obj,ensure_ascii=False)+'\n').encode()
        self.wfile.write(('%x\r\n'%len(payload)).encode()+payload+b'\r\n')

    def do_POST(self):
        size = int(self.headers.get('Content-Length','0'))
        if self.path != '/api/chat' or not 0 < size <= 4000000:
            return self.send_error(400)
        body = json.loads(self.rfile.read(size))
        print(json.dumps(body),flush=True)
        response = sys.stdin.readline()
        if not response:
            return self.send_error(503)
        self.send_response(200)
        self.send_header('Content-Type','application/x-ndjson')
        self.send_header('Transfer-Encoding','chunked')
        self.send_header('Connection','close')
        self.end_headers()
        self.chunk(dict(message=dict(role='assistant',content=json.loads(response).replace('\n',' ')),done=False))
        self.chunk(dict(done=True))
        self.wfile.write(b'0\r\n\r\n')


server = HTTPServer((sys.argv[1],11544),Relay)
print('READY',flush=True)
while True:
    ready,_,_ = select.select([sys.stdin,server],[],[])
    if sys.stdin in ready:
        break
    server.handle_request()
