// Input is a temporary test session and gateway responses piped from smoke.py.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
(async () => {
    const data = JSON.parse(require('fs').readFileSync(0,'utf8'));
    const browser = await chromium.launch({channel:'chrome', headless:true});
    try {
        const p = await browser.newPage();
        await p.route('**/*', route => route.request().url().startsWith(data.base + '/') ? route.continue() : route.abort());
        await p.addInitScript(s => localStorage.setItem('sessionId', s),data.sid);
        await p.goto(data.base + '/');
        p.setDefaultTimeout(7000);
        await p.waitForFunction(() => typeof displayExcelPreview === 'function' && !!window.echarts);
        const files = p.waitForResponse(r => r.url().endsWith('/api/file/list'));
        await p.evaluate(() => switchPage('files'));
        assert.equal((await (await files).json()).errorCode,0);
        await p.waitForFunction(() => document.querySelector('#files-page').innerText.includes('smoke.xlsx'));
        await p.evaluate(() => switchPage('chat'));
        await p.evaluate(file => displayExcelPreview(file), data.file);
        await p.locator('#excel-preview .excel-header button').click();
        const report = p.locator('dialog.report-dialog pre');
        const text = await report.innerText();
        assert.match(text,/合计 11\b/);
        const download = p.waitForEvent('download');
        await p.getByText('下载文字报告',{exact:true}).click();
        const path = await (await download).path();
        assert.equal(require('fs').readFileSync(path,'utf8').trim(),text.trim());
        await p.keyboard.press('Escape');
        await p.evaluate(schema => {

            switchToDatabaseChatPage({tables:['sample'],tableSchema:{...schema,tableName:'sample'},tableData:schema.tableData});
        }, data.schema);
        await p.locator('#table-preview-content .excel-header button').click();
        assert.match(await report.innerText(),/合计 42\b/);
        await p.keyboard.press('Escape');
        await p.evaluate(() => {
            const container = document.getElementById('db-result-content');
            container.textContent = '测试图表';
            const chart = document.createElement('div');
            container.append(chart);
            echarts.init(chart,null,{width:320,height:200}).setOption({animation:false,series:[{type:'pie',data:[{value:1}]}]});
            document.querySelector('#db-result-analysis .report-tools button').click();
        });
        assert.match(await report.innerText(), /测试图表/);
        await p.keyboard.press('Escape');
        const png = p.waitForEvent('download');
        await p.evaluate(()=>document.querySelector('#db-result-analysis .report-tools button:last-child').click());
        assert.equal(require('fs').readFileSync(await (await png).path()).toString('ascii',1,4),'PNG');
        console.log('Chrome: Excel + SQLite summaries, text preview, TXT and PNG OK');
    } finally { await browser.close(); }
})().catch(e => {console.error(e.message);process.exitCode=1});
