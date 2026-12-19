// 只读取用户当前看到的表格。统计与 AI 会话、原文件相互独立。
(() => {
    const modal = document.createElement('dialog');
    modal.className = 'report-dialog';
    modal.innerHTML = '<form method="dialog"><strong>报告预览</strong><button>关闭</button></form><pre></pre><footer></footer>';
    document.body.append(modal);

    function summarize(table, title) {
        const [head, ...rows] = table.rows;
        if (!rows.length || !head.querySelector('th')) return '';
        const offset = table.id === 'excel-table' ? 1 : 0;
        const columns = Array.from(head.cells).slice(offset);
        const lines = [title, '当前页 · ' + rows.length + ' 行 × ' + columns.length + ' 列',
            '仅统计当前预览。空白单独计数，数值计算仅包含十进制数字，最多显示 6 位小数。'];
        const fmt = n => n.toLocaleString('zh-CN', {maximumFractionDigits: 6});
        columns.forEach((column, i) => {
            const values = rows.map(row => {
                const cell = row.cells[i + offset];
                return (cell?.title || cell?.textContent || '').trim();
            }).filter(Boolean);
            const nums = values.filter(v => /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i.test(v))
                .map(Number).filter(Number.isFinite);
            lines.push('', column.textContent || '列 ' + (i + 1),
                '非空 ' + values.length + '　空白 ' + (rows.length - values.length) +
                '　不同值 ' + new Set(values).size);
            if (nums.length) {
                const total = nums.reduce((a,b) => a + b, 0);
                lines.push('数值 ' + nums.length + '　合计 ' + fmt(total) + '　均值 ' + fmt(total / nums.length),
                    '最小 ' + fmt(Math.min(...nums)) + '　最大 ' + fmt(Math.max(...nums)));
            }
        });
        return lines.join('\n');
    }

    function button(parent, label, run) {
        const b = document.createElement('button');
        b.type = 'button';
        b.textContent = label;
        b.addEventListener('click', run);
        parent.append(b);
    }

    function save(text) {
        const url = URL.createObjectURL(new Blob(['\uFEFF', text], {type:'text/plain;charset=utf-8'}));
        const link = document.createElement('a');
        link.href = url;
        link.download = 'Chat2Data_报告_' + Date.now() + '.txt';
        link.click();
        setTimeout(() => URL.revokeObjectURL(url), 30000);
    }

    function preview(text) {
        if (!text) return showMessage('暂无可预览的数据或文字结果', 'info');
        modal.querySelector('pre').textContent = text;
        const footer = modal.querySelector('footer');
        footer.replaceChildren();
        button(footer, '下载文字报告', () => save(text));
        button(footer, '创建邮件草稿', () => {
            const uri = 'mailto:?subject=Chat2Data&body=' + encodeURIComponent(text);
            if (uri.length > 1800) {
                save(text);
                footer.querySelector('small').textContent = '正文过长，已触发下载。请在邮件客户端手动添加文件。';
                return;
            }
            location.href = uri;
        });
        const note = document.createElement('small');
        note.textContent = '草稿需要本机邮件客户端，请自行核对收件人和内容后发送。';
        footer.append(note);
        modal.showModal();
        modal.querySelector('pre').scrollTop = 0;
    }

    for (const db of [false, true]) {
        const table = document.getElementById(db ? 'table-data' : 'excel-table');
        const heading = document.getElementById(db ? 'table-name' : 'excel-file-name');
        const result = document.getElementById(db ? 'db-result-content' : 'result-content');
        const tools = document.createElement('div');
        tools.className = 'report-tools';
        result.before(tools);
        button(heading.parentElement, '当前页统计', () => {
            const name = db ? heading.textContent : [heading.textContent, currentSheetName].join(' / ');
            const page = db ? APP_STATE.databases.tablePagination.currentPage : excelCurrentPage;
            preview(summarize(table, name + ' · 第 ' + page + ' 页'));
        });
        button(tools, '预览文字结果与导出', () => preview(result.innerText.trim()));
        button(tools, '保存图表 PNG', () => {
            const charts = Array.from(result.querySelectorAll('canvas')).filter(c => c.width && c.height);
            if (!charts.length) return showMessage('当前没有可保存的图表', 'info');
            charts.forEach((canvas, index) => {
                const link = document.createElement('a');
                link.download = 'Chat2Data_' + (index + 1) + '.png';
                link.href = canvas.toDataURL('image/png');
                link.click();
            });
        });
        if (!db) window.downloadResult = () => result.innerText.trim()
            ? save(result.innerText.trim()) : showMessage('暂无可下载的结果', 'info');
    }
})();
