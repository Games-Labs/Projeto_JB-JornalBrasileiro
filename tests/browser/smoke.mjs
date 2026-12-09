// =====================================================================
// JB — Teste de fumaça no navegador (Chrome headless pelo protocolo DevTools, sem dependências)
// Sobe um servidor estático que aplica o bloco /* do _headers (CSP), abre cada página em várias
// larguras e aponta: erros de JavaScript, violações de CSP, rolagem horizontal e erro de carga.
// Uso:  node tests/browser/smoke.mjs [largura,largura,...] [página ...]
//       CHROME=/caminho/do/chrome node tests/browser/smoke.mjs
// Padrão: 320,390,1500,1920 px nas páginas públicas principais. O site usa o Supabase de
// config.js (só leitura, sem login). Sem as Functions do Cloudflare, os serviços externos da capa
// (tempo, cotações, futebol) tentam a rede direto e a CSP bloqueia: isso é esperado e não conta.
// =====================================================================
import { startServer, startChrome, openTab, sleep } from './lib.mjs';

const args = process.argv.slice(2);
const widths = (args[0] && /^\d+(,\d+)*$/.test(args[0]) ? args.shift() : '320,390,1500,1920').split(',').map(Number);
const pages = args.length ? args : ['index.html', 'pages/noticias.html', 'pages/politica.html', 'pages/educa.html', 'pages/sobre.html',
    'pages/denuncias.html', 'pages/login.html', 'pages/arquivo.html', 'pages/autor.html', 'pages/institucional.html', 'pages/admin-seguranca.html'];
const EXPECTED = /api\.open-meteo|awesomeapi|olinda\.bcb|thesportsdb|wikipedia\.org|\/api\/(ext|local|verify|push)\b|Failed to load resource: the server responded with a status of 404/;
const { server, base } = await startServer();
const { chrome, port } = await startChrome();

async function check(page, width) {
    const problems = [];
    const { send, close } = await openTab(port, m => {
        if (m.method === 'Runtime.exceptionThrown') problems.push('JS: ' + String(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text).split('\n')[0]);
        if (m.method === 'Log.entryAdded' && m.params.entry.level === 'error' && !EXPECTED.test(m.params.entry.text)) problems.push('log: ' + m.params.entry.text.slice(0, 160));
        if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error') problems.push('console: ' + m.params.args.map(a => a.value ?? a.description ?? '').join(' ').slice(0, 160));
    });
    await send('Runtime.enable'); await send('Log.enable'); await send('Page.enable');
    await send('Emulation.setDeviceMetricsOverride', { width, height: 900, deviceScaleFactor: 1, mobile: width < 600 });
    await send('Page.navigate', { url: base + page }); await sleep(5000);
    const r = await send('Runtime.evaluate', { returnByValue: true, expression: `({ overflow: document.documentElement.scrollWidth - document.documentElement.clientWidth, loadError: !!(window.JB && JB.loadError), header: !!document.querySelector('#site-top header, .site-header') })` });
    const v = r.result.value;
    if (v.overflow > 0) problems.push('rolagem horizontal de ' + v.overflow + ' px');
    if (v.loadError) problems.push('JB.loadError (falha ao carregar dados)');
    if (!v.header) problems.push('sem cabeçalho');
    await close();
    return problems;
}

let failed = 0;
for (const page of pages) for (const w of widths) {
    const p = await check(page, w);
    if (p.length) failed++;
    console.log((p.length ? '✖ ' : '✔ ') + page + ' @' + w + 'px' + (p.length ? '\n    ' + [...new Set(p)].join('\n    ') : ''));
}
chrome.kill(); server.close();
console.log(failed ? `\n${failed} verificação(ões) com problema` : '\nTudo certo');
process.exit(failed ? 1 : 0);
