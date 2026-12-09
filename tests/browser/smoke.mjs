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
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = path.resolve(fileURLToPath(new URL('../../', import.meta.url)));
const args = process.argv.slice(2);
const widths = (args[0] && /^\d+(,\d+)*$/.test(args[0]) ? args.shift() : '320,390,1500,1920').split(',').map(Number);
const pages = args.length ? args : ['index.html', 'pages/noticias.html', 'pages/politica.html', 'pages/educa.html', 'pages/sobre.html',
    'pages/denuncias.html', 'pages/login.html', 'pages/arquivo.html', 'pages/autor.html', 'pages/institucional.html', 'pages/admin-seguranca.html'];
const EXPECTED = /api\.open-meteo|awesomeapi|olinda\.bcb|thesportsdb|wikipedia\.org|\/api\/(ext|local|verify|push)\b|Failed to load resource: the server responded with a status of 404/;

// ---------- servidor estático com o _headers ----------
const headers = {}; let block = null;
for (const line of fs.readFileSync(path.join(root, '_headers'), 'utf8').split(/\r?\n/)) {
    if (/^\S/.test(line) && !line.startsWith('#')) block = line.trim();
    else if (block === '/*' && /^\s+\S+:/.test(line)) { const i = line.indexOf(':'); headers[line.slice(0, i).trim()] = line.slice(i + 1).trim(); }
}
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.webp': 'image/webp', '.png': 'image/png',
    '.svg': 'image/svg+xml', '.woff2': 'font/woff2', '.ico': 'image/x-icon', '.webmanifest': 'application/manifest+json', '.jpg': 'image/jpeg' };
const server = http.createServer((req, res) => {
    let p = decodeURIComponent(new URL(req.url, 'http://x').pathname); if (p.endsWith('/')) p += 'index.html';
    const f = path.join(root, p);
    if (!f.startsWith(root) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end('404'); }
    res.writeHead(200, Object.assign({ 'Content-Type': TYPES[path.extname(f)] || 'application/octet-stream' }, headers));
    fs.createReadStream(f).pipe(res);
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const base = 'http://127.0.0.1:' + server.address().port + '/';

// ---------- Chrome ----------
const chromePath = process.env.CHROME || ['C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
    '/usr/bin/google-chrome', '/usr/bin/chromium', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'].find(p => fs.existsSync(p));
if (!chromePath) { console.error('Chrome não encontrado: defina CHROME=/caminho/do/chrome'); process.exit(2); }
const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'jb-chrome-'));
const chrome = spawn(chromePath, ['--headless=new', '--remote-debugging-port=0', '--user-data-dir=' + profile, '--no-first-run', '--force-prefers-no-reduced-motion', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
const wsUrl = await new Promise((resolve, reject) => {
    let buf = ''; chrome.stderr.on('data', d => { buf += d; const m = /DevTools listening on (ws:\/\/\S+)/.exec(buf); if (m) resolve(m[1]); });
    setTimeout(() => reject(new Error('Chrome não abriu')), 15000);
});
const port = new URL(wsUrl).port;
const sleep = ms => new Promise(r => setTimeout(r, ms));

async function check(page, width) {
    const t = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
    const ws = new WebSocket(t.webSocketDebuggerUrl); await new Promise(r => ws.onopen = r);
    let id = 0; const pend = {}; const problems = [];
    const send = (method, params = {}) => new Promise(r => { const i = ++id; pend[i] = r; ws.send(JSON.stringify({ id: i, method, params })); });
    ws.onmessage = e => {
        const m = JSON.parse(e.data);
        if (m.id && pend[m.id]) { pend[m.id](m.result || m); delete pend[m.id]; return; }
        if (m.method === 'Runtime.exceptionThrown') problems.push('JS: ' + String(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text).split('\n')[0]);
        if (m.method === 'Log.entryAdded' && m.params.entry.level === 'error' && !EXPECTED.test(m.params.entry.text)) problems.push('log: ' + m.params.entry.text.slice(0, 160));
        if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error') problems.push('console: ' + m.params.args.map(a => a.value ?? a.description ?? '').join(' ').slice(0, 160));
    };
    await send('Runtime.enable'); await send('Log.enable'); await send('Page.enable');
    await send('Emulation.setDeviceMetricsOverride', { width, height: 900, deviceScaleFactor: 1, mobile: width < 600 });
    await send('Page.navigate', { url: base + page }); await sleep(5000);
    const r = await send('Runtime.evaluate', { returnByValue: true, expression: `({ overflow: document.documentElement.scrollWidth - document.documentElement.clientWidth, loadError: !!(window.JB && JB.loadError), header: !!document.querySelector('#site-top header, .site-header') })` });
    const v = r.result.value;
    if (v.overflow > 0) problems.push('rolagem horizontal de ' + v.overflow + ' px');
    if (v.loadError) problems.push('JB.loadError (falha ao carregar dados)');
    if (!v.header) problems.push('sem cabeçalho');
    ws.close(); await fetch(`http://127.0.0.1:${port}/json/close/${t.id}`);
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
