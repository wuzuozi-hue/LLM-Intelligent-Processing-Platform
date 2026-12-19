// Only for tests/otp-lab.sh, using an SSH tunnel to the lab gateway.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {execFileSync}=require('node:child_process');
const path=require('node:path'), fs=require('node:fs');
const dir=path.join(process.env.LOCALAPPDATA,'Chat2DataLab');
const ip=fs.readFileSync(path.join(dir,'guest-ip.txt'),'utf8').trim();
function lab(cmd){
    return execFileSync('ssh.exe',['-i',path.join(dir,'ssh/id_ed25519'),'-o','UserKnownHostsFile='+path.join(dir,'ssh/known_hosts'),
        '-o','HostKeyAlias=chat2data-lab','-o','StrictHostKeyChecking=yes','-o','BatchMode=yes','-o','KexAlgorithms=curve25519-sha256',
        'chatlab@'+ip,'cd otp-lab && '+cmd],{encoding:'utf8'}).trim();
}
const base='http://127.0.0.1:18000', email='otp+lab@example.invalid', phone='13800000000';
async function api(route,body,ok=true){
    const r=route==='info'?await fetch(base+'/api/user/info?'+new URLSearchParams({requestId:randomUUID(),...body})):await fetch(base+'/api/user/'+route,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({requestId:randomUUID(),...body})});
    const data=await r.json();
    assert.equal(data.errorCode===0,ok,route+' '+data.errorMsg);
    return data.result;
}
(async()=>{
    const browser=await chromium.launch({channel:'chrome'});
    const p=await browser.newPage({viewport:{width:1360,height:900}});
    p.setDefaultTimeout(10000);
    p.on('pageerror',e=>console.log('page',e.message.slice(0,80)));
    await p.route('**/*',r=>r.request().url().startsWith(base+'/')?r.continue():r.abort());
    async function send(mode){
        const form=p.locator('form[data-otp='+mode+']');
        await form.locator('[name=contact]').fill(mode==='email'?email:phone);
        const resp=p.waitForResponse(r=>r.url().endsWith('/api/user/code'));
        await form.locator('[data-send]').click();
        const reply=await (await resp).json();
        assert.equal(reply.errorCode,0,reply.errorMsg);
        const verifyCode=lab('for i in $(seq 1 30); do test -s out/'+(mode==='email'?'mail':'sms')+' && break; sleep 0.2; done; cat out/'+(mode==='email'?'mail':'sms'));
        assert.ok(/^\d{6}$/.test(verifyCode));
        await form.locator('[name=otp]').fill(verifyCode);
        return {codeId:reply.result.codeId,verifyCode};
    }
    async function verify(mode){
        const resp=p.waitForResponse(r=>r.url().endsWith('/api/user/vcode/login'));
        await p.locator('form[data-otp='+mode+'] [type=submit]').click();
        if(mode!=='bind'){
            await resp;
            await p.waitForURL('**/index.html');
            return p.evaluate(()=>localStorage.getItem('sessionId'));
        }
        const reply=await (await resp).json();
        assert.equal(reply.errorCode,0,reply.errorMsg);
        return reply.result.sessionId;
    }
    try {
        lab('test -f lab.yml && test -f out/sink.pem');
        if(!process.argv.includes('--reuse')) await api('register',{nickname:'otpsandbox',email,password:'Test7'+randomUUID().slice(0,7)});
        await api('code',{phone:'123'},false);
        await api('code',{phone,bindSessionId:'missing'},false);
        await p.goto(base+'/login.html');
        await p.click('[data-tab=email-login]');
        const mail=await send('email');
        await api('code',{email},false);
        await api('vcode/login',{...mail,email:'other@example.invalid'},false);
        const sid=await verify('email');
        await api('vcode/login',{email,...mail},false);
        console.log('Email login, cooldown, destination check and replay rejection passed');
        await p.waitForSelector('[data-page=profile]');
        await p.waitForLoadState('networkidle');
        await p.click('[data-page=profile]');
        await p.click('.otp-bind summary');
        const binding=await send('bind');
        await api('vcode/login',{phone,...binding},false);
        assert.equal(await verify('bind'),sid);
        const before=(await api('info',{sessionId:sid})).userInfo;
        assert.equal(before.email,email);
        await api('logout',{sessionId:sid});
        lab('bash tests/otp-lab.sh reset');
        await p.goto(base+'/login.html');
        await p.click('[data-tab=sms-login]');
        await p.screenshot({path:'output/otp-login.png',animations:'disabled'});
        const sms=await send('sms');
        const next=await verify('sms');
        assert.notEqual(sid,next);
        assert.equal((await api('info',{sessionId:next})).userInfo.email,email);
        await api('vcode/login',{phone,...sms},false);
        console.log('Phone binding, purpose isolation, SMS login into original account passed');
        lab('bash tests/otp-lab.sh reset');
        const {codeId}=await api('code',{phone});
        const valid=lab('cat out/sms');
        const wrong=valid==='111111'?'222222':'111111';
        for(let i=0;i<5;i++) await api('vcode/login',{phone,codeId,verifyCode:wrong},false);
        await api('vcode/login',{phone,codeId,verifyCode:valid},false);
        console.log('Five failures invalidate the challenge');
    } catch(e){console.log((await p.locator('body').innerText()).slice(-220));throw e;} finally {await browser.close();}
})().catch(e=>{console.error(e.message,e.stack?.split('\n').slice(1,4));process.exitCode=1;});
