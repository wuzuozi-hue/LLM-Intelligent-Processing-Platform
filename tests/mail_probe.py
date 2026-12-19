"""Use the Ubuntu 22.04 builder with --network none. No external address is contacted."""
import asyncore
import smtpd
import subprocess
import threading

messages = []


class Sink(smtpd.SMTPServer):
    def process_message(self, peer, mailfrom, rcpttos, data, **kwargs):
        assert mailfrom == 'training@example.invalid'
        assert rcpttos == ['recipient@example.invalid']
        messages.append(data.decode('utf-8'))


sink = Sink(('127.0.0.1',15252),None)
try:
    threading.Thread(target=asyncore.loop, kwargs={'timeout':0.2}, daemon=True).start()
    subprocess.run(['/tmp/mail_probe'],check=True,timeout=30)
finally:
    sink.close()
assert len(messages)==2
assert '<b>123456</b>' in messages[0] and '验证码' in messages[0]
assert 'Subject: Report' in messages[1] and 'Chat2Data SMTP probe' in messages[1]
print('SMTP loopback OK: queued code + report')
