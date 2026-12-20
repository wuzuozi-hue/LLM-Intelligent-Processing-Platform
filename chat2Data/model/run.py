"""Keep the private SSH channel open for the life of the project."""
from bridge import LAB, LOCAL, CLOUD, answer
from pathlib import Path
import json
import os
import subprocess
import sys
import time

mode = sys.argv[1]
target = 'chatlab@' + (LAB/'guest-ip.txt').read_text().strip()
opts = ['-i',str(LAB/'ssh/id_ed25519'),'-o','UserKnownHostsFile='+str(LAB/'ssh/known_hosts'),
        '-o','HostKeyAlias=chat2data-lab','-o','StrictHostKeyChecking=yes','-o','BatchMode=yes',
        '-o','IdentitiesOnly=yes','-o','ServerAliveInterval=20','-o','ServerAliveCountMax=3',
        '-o','KexAlgorithms=curve25519-sha256']
env = os.environ.copy()
env.pop('CHAT2DATA_DEEPSEEK_KEY',None)
relay = Path(__file__).with_name('relay.py')
subprocess.run(['scp.exe','-q',*opts,str(relay),target+':chat2data/relay.py'],env=env,check=True)
command = "cd chat2data && python3 relay.py $(sudo -n docker network inspect bridge --format '{{(index .IPAM.Config 0).Gateway}}')"
from runtime import serve
with subprocess.Popen(['ssh.exe','-T',*opts,target,command],stdin=subprocess.PIPE,
                      stdout=subprocess.PIPE,env=env,text=True,encoding='ascii') as proc:
    serve(proc.stdout,proc.stdin,mode)
