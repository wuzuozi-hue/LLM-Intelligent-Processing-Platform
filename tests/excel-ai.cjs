const { chromium } = require('playwright');
const {randomUUID} = require('node:crypto');
const assert = require('node:assert/strict');
const base = 'http://127.0.0.1:'+(process.env.LAB_PORT||8000);
const requestId = randomUUID(), nickname = 'flow'+requestId.slice(0,8);
const password = 'Q7x'+randomUUID().slice(0,8);
async function post(route,data) {
    const res = await fetch(base+'/api/'+route,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({requestId,...data})});
    const out = await res.json();
    assert.equal(out.errorCode,0,route+' '+out.errorMsg);
    return out.result;
}
(async()=>{
    require('node:fs').mkdirSync('output',{recursive:true});
    const browser = await chromium.launch({channel:process.env.LAB_BROWSER||'chrome'});
    const p=await browser.newPage({viewport:{width:1536,height:960}});
    p.setDefaultTimeout(45000);
    let sessionId,fileId,chatSessionId;
    try {
        await post('user/register',{nickname,email:nickname+'@example.invalid',password});
        console.log('Test account',nickname);
        await p.route('**/*',r=>r.request().url().startsWith(base+'/')?r.continue():r.abort());
        p.on('pageerror',e=>console.log('JS error',e.message.slice(0,150)));
        p.on('response',async r=>{
            const path=new URL(r.url()).pathname;
            if(!path.startsWith('/api/'))return;
            console.log(r.status(),path);
            try{
                if(path.endsWith('sendStreamMessage')){const t=(await r.body()).toString('utf8'); assert.ok(t.includes('<CHART_DATA>')); return}
                const {result}=await r.json();
                if(result?.sessionId)sessionId=result.sessionId;
                if(result?.chatSessionId)chatSessionId=result.chatSessionId;
                if(result?.fileId)fileId=result.fileId;
            }catch{}
        });
        await p.goto(base+'/login.html');
        await p.fill('#passwd-username',nickname);
        await p.fill('#passwd-password',password);
        await p.click('#passwd-login-btn');
        await p.waitForFunction(()=>document.querySelector('#model-select')?.value);
        const selected=await p.inputValue('#model-select');
        console.log('Selected',selected);
        if (selected!=='qwen3:4b' && !process.argv.includes('--cloud')) throw Error('Cloud tests require --cloud');
        if (process.argv.includes('--session-first')) {
            await p.click('#new-session-btn');
            await p.waitForFunction(()=>window.APP_STATE.currentSession?.id && !APP_STATE.creatingSession);
        }
        await p.waitForFunction(()=>!document.querySelector('#upload-btn').disabled);
        const chooser=p.waitForEvent('filechooser');
        await p.click('#upload-btn');
        await (await chooser).setFiles('练习数据/订单.xlsx');
        await p.waitForFunction(()=>window.APP_STATE.currentSession?.fileId && document.querySelector('#excel-table').innerText.includes('杭州'));
        await p.fill('#message-input','按城市汇总销售金额，从高到低排序，生成柱状图');
        await p.click('#send-btn');
        await p.waitForSelector('#result-content canvas',{state:'attached',timeout:45000});
        await p.waitForSelector('#result-content canvas');
        await p.waitForTimeout(1200);
        const option = await p.evaluate(()=>{
            const c=document.querySelector('#result-content [_echarts_instance_]');
            const o=echarts.getInstanceByDom(c).getOption();
            return [o.series[0].type,o.xAxis[0].data,o.series[0].data,c.clientWidth,c.clientHeight];
        });
        console.log('ECharts',option);
        assert.deepEqual(option.slice(0,3),['bar',['杭州','上海'],[200,90]]);
        assert.ok(option[3]>0&&option[4]>0);
        assert.match(await p.locator('.query-inspector pre').textContent(),/SUM\(.*amount.*GROUP BY.*city/i);
        await p.waitForTimeout(2000);
        await p.screenshot({path:'output/excel-ai.png'});
        await p.fill('#message-input','按城市计算平均金额，用饼图展示');
        await p.click('#send-btn');
        await p.waitForFunction(()=>document.querySelectorAll('#result-content canvas').length>=2);
        const pie=await p.evaluate(()=>{
            const c=[...document.querySelectorAll('#result-content [_echarts_instance_]')].at(-1);
            const s=echarts.getInstanceByDom(c).getOption().series[0];
            return [s.type,Object.fromEntries(s.data.map(d=>[d.name,d.value]))];
        });
        console.log('Follow-up',pie);
        await p.waitForTimeout(1800);
        const painted=await p.locator('#result-content canvas').last().evaluate(canvas=>{
            const data=canvas.getContext('2d').getImageData(0,0,canvas.width,canvas.height).data;
            let colored=0;
            for(let i=0;i<data.length;i+=4) if(data[i+3]>100 && Math.abs(data[i]-data[i+2])>35) colored++;
            return colored;
        });
        assert.ok(painted>3000,'Pie chart must have visible colored sectors');
        await p.screenshot({path:'output/excel-followup.png'});
        if(process.argv.includes('--restart')){
            const env={...process.env};
            for(const k of Object.keys(env)) if(k.toLowerCase()==='psmodulepath') delete env[k];
            require('node:child_process').execFileSync('powershell.exe',
                ['-NoProfile','-ExecutionPolicy','Bypass','-File','./Open-Chat2Data.ps1','-SyncModel','-NoBrowser'],
                {env,timeout:200000,stdio:'inherit'});
        }
        const history=await post('ai/history',{sessionId,chatSessionId});
        assert.equal(history.fileId,fileId);
        assert.ok(history.messageList.some(m=>m.role==='assistant' && m.content.includes('ColumnChart')));
        assert.ok(history.messageList.some(m=>m.role==='assistant' && m.content.includes('PieChart')));
        console.log('History and file association OK');
        assert.deepEqual(pie,['pie',{'杭州':100,'上海':45}]);
        await p.fill('#message-input','只统计金额大于80的订单，按城市汇总销售金额，生成柱状图');
        await p.click('#send-btn');
        await p.waitForFunction(()=>document.querySelectorAll('#result-content canvas').length>=3,null,{timeout:45000});
        await p.waitForTimeout(1800);
        const filtered=await p.evaluate(()=>{
            const el=[...document.querySelectorAll('#result-content [_echarts_instance_]')].at(-1);
            const o=echarts.getInstanceByDom(el).getOption();
            return [o.series[0].type,o.xAxis[0].data,o.series[0].data];
        });
        console.log('Filtered',filtered);
        assert.deepEqual(filtered,['bar',['杭州','上海'],[120,90]]);
        assert.match(await p.locator('.query-inspector pre').last().textContent(),/WHERE.*amount.*> *80/i);
        await p.screenshot({path:'output/excel-filter.png'});
        if(process.argv.includes('--repeat')){
            const requests=async()=>Number((await (await fetch('http://127.0.0.1:11545/metrics')).text())
                .match(/^analysis_requests_total (\d+)/m)[1]);
            const before=await requests();
            await p.fill('#message-input','只统计金额大于80的订单，按城市汇总销售金额，生成柱状图');
            await p.click('#send-btn');
            await p.waitForFunction(()=>document.querySelectorAll('#result-content canvas').length>=4,null,{timeout:45000});
            const data=await p.evaluate(()=>{
                const el=[...document.querySelectorAll('#result-content [_echarts_instance_]')].at(-1);
                return echarts.getInstanceByDom(el).getOption().series[0].data;
            });
            assert.deepEqual(data,[120,90]);
            const delta=(await requests())-before;
            console.log('Repeat query, model calls:',delta);
            assert.equal(delta,1);
        }
    } catch(e) {
        console.log((await p.locator('body').innerText()).slice(-460));
        if (process.env.FLOW_DEBUG) await p.screenshot({path:'output/flow-debug.png'});
        throw e;
    } finally {
        await browser.close();
        if(sessionId){
            if(chatSessionId)await post('ai/delete',{sessionId,chatSessionId}).catch(e=>console.log(e.message));
            if(fileId)await fetch(base+'/api/file/'+fileId+'?'+new URLSearchParams({requestId,sessionId,fileId}),{method:'DELETE'});
            await post('user/logout',{sessionId});
        }
    }
})().catch(e=>{console.error(e.message);process.exitCode=1});
