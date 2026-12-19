document.querySelectorAll('form[data-otp]').forEach(form=>{
    const mode=form.dataset.otp, bind=mode==='bind';
    const address=form.elements.contact, otp=form.elements.otp;
    const send=form.querySelector('[data-send]'), submit=form.querySelector('[type=submit]');
    const status=form.querySelector('[role=status]');
    let codeId=null, contact=null;
    function note(text,error=false){
        status.textContent=text;
        status.classList.toggle('error',error);
    }
    address.addEventListener('input',()=>{ codeId=null; otp.value=''; note(''); });
    send.addEventListener('click',async()=>{
        const value=address.value.trim();
        if(mode==='email' ? !EmailValidator.validate(value) : !/^1[3-9]\d{9}$/.test(value)){
            note(mode==='email'?'请输入正确的邮箱地址':'请输入 11 位中国大陆手机号',true);
            return;
        }
        contact=mode==='email'?{email:value}:{phone:value};
        if(bind){
            contact.bindSessionId=SessionManager.getSessionId();
            if(!contact.bindSessionId) return note('请重新登录后绑定',true);
        }
        send.disabled=address.disabled=submit.disabled=true;
        codeId=null;
        note('正在申请验证码…');
        try{
            const r=await AuthAPI.getCode(contact);
            if(r.errorCode!==0 || !r.result?.codeId) throw Error(r.errorMsg || '发送失败');
            codeId=r.result.codeId;
            note((bind?'请查收短信。':'如已注册或绑定，请查收验证码。')+'验证码 5 分钟内有效。');
            otp.focus();
            let seconds=60;
            send.textContent='60 秒后重发';
            const timer=setInterval(()=>{
                send.textContent=--seconds+' 秒后重发';
                if(!seconds){clearInterval(timer);send.disabled=false;send.textContent='重新获取';}
            },1000);
        }catch(e){
            send.disabled=false;
            note(e.message,true);
        }finally{address.disabled=submit.disabled=false;}
    });
    form.addEventListener('submit',async e=>{
        e.preventDefault();
        if(!codeId) return note('请先获取验证码',true);
        if(bind && contact.bindSessionId!==SessionManager.getSessionId()) return note('请重新获取验证码',true);
        submit.disabled=address.disabled=true;
        try{
            const r=await AuthAPI.vcodeLogin(contact,otp.value.trim(),codeId);
            if(r.errorCode!==0 || !r.result?.sessionId) throw Error(r.errorMsg || '验证失败');
            codeId=null;
            if(bind){form.reset();note('已绑定。下次可以使用短信登录。');return;}
            SessionManager.saveSessionId(r.result.sessionId);
            sessionStorage.setItem('justLoggedIn','true');
            location.href='index.html';
        }catch(e){note(e.message,true);}
        finally{submit.disabled=address.disabled=false;}
    });
});
