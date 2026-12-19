"""Test-only SMTP and HTTPS endpoints. Run on the isolated Compose network."""
import asyncore, smtpd, threading, ssl, re, json
from http.server import HTTPServer, BaseHTTPRequestHandler
from urllib.parse import parse_qs
from pathlib import Path

class Mail(smtpd.SMTPServer):
    def process_message(self,peer,sender,recipients,data,**kwargs):
        assert recipients==['otp+lab@example.invalid']
        Path('/out/mail').write_bytes(re.search(rb'<b>(\d{6})</b>',data)[1])

class SMS(BaseHTTPRequestHandler):
    def do_POST(self):
        fields=parse_qs(self.rfile.read(int(self.headers['Content-Length'])).decode())
        assert self.path=='/v2/sms/single_send.json'
        assert fields['apikey']==['fake-key'] and fields['mobile']==['13800000000']
        code=re.fullmatch(r'【测试】验证码(\d{6})，5分钟有效。',fields['text'][0])[1]
        Path('/out/sms').write_text(code)
        body=json.dumps({'code':0}).encode()
        self.send_response(200)
        self.send_header('Content-Length',str(len(body)))
        self.send_header('Content-Type','application/json')
        self.end_headers()
        self.wfile.write(body)

mail=Mail(('0.0.0.0',15252),None)
threading.Thread(target=asyncore.loop,daemon=True).start()
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain('/out/sink.pem','/out/sink.key')
server=HTTPServer(('0.0.0.0',443),SMS)
server.socket=ctx.wrap_socket(server.socket,server_side=True)
server.serve_forever()
