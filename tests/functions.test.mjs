// Cloudflare Pages Functions, sem rede: o fetch global é trocado por respostas simuladas.
// Os arquivos de functions/ são módulos ES com extensão .js; sem package.json no projeto, o teste
// copia cada um para um .mjs temporário antes de importar.
import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const tmp = mkdtempSync(join(tmpdir(), 'jb-fn-'));
async function load(rel) {
    const dest = join(tmp, rel.replace(/[\\/]/g, '_') + '.mjs');
    writeFileSync(dest, readFileSync(join(root, rel), 'utf8'));
    return import(pathToFileURL(dest).href);
}
const rss = await load('functions/api/rss.js');
const verify = await load('functions/api/verify.js');
const push = await load('functions/api/push.js');

// fetch simulado: cada chamada consulta `routes` (função (url, init) => Response | undefined)
let routes, calls;
beforeEach(() => { calls = []; routes = () => undefined; });
globalThis.fetch = async (url, init) => {
    calls.push({ url: String(url), init });
    const r = routes(String(url), init || {});
    if (!r) throw new Error('sem rota simulada: ' + url);
    return r;
};
const jsonRes = (body, status) => new Response(JSON.stringify(body), { status: status || 200, headers: { 'Content-Type': 'application/json' } });
const req = (body, headers) => new Request('https://jb.test/api/x', { method: 'POST', headers: Object.assign({ 'Content-Type': 'application/json' }, headers || {}), body: JSON.stringify(body) });

/* ---------- /api/rss ---------- */
test('rss.allowedUrl recusa endereços internos e não https', () => {
    for (const bad of ['http://exemplo.com/feed', 'https://localhost/feed', 'https://10.0.0.1/f', 'https://192.168.1.1/f', 'https://169.254.169.254/latest',
        'https://[::1]/f', 'https://2130706433/f', 'https://0x7f000001/f', 'https://user:pw@exemplo.com/f', 'https://exemplo.com:8443/f', 'https://intranet/f'])
        assert.equal(rss.allowedUrl(bad), null, bad);
    assert.ok(rss.allowedUrl('https://agenciabrasil.ebc.com.br/rss/ultimasnoticias/feed.xml'));
});

test('rss.parseFeed lê RSS e Atom como texto puro e só com links http/https', () => {
    const rssXml = `<?xml version="1.0"?><rss><channel><title>Fonte &amp; Cia</title>
      <item><title><![CDATA[Título <b>forte</b>]]></title><link>https://exemplo.com/a</link><description>&lt;img src=x onerror=alert(1)&gt;Resumo</description><pubDate>Mon, 07 Dec 2026 10:00:00 GMT</pubDate></item>
      <item><title>Mau</title><link>javascript:alert(1)</link></item></channel></rss>`;
    const f = rss.parseFeed(rssXml, 'https://exemplo.com/feed');
    assert.equal(f.title, 'Fonte & Cia');
    const a = f.items.find(i => i.link === 'https://exemplo.com/a');
    assert.ok(a);
    assert.ok(!/[<>]/.test(a.title) && !/[<>]/.test(a.summary), 'sem HTML');
    assert.ok(!f.items.some(i => /^javascript:/i.test(i.link)));
    const atom = rss.parseFeed('<feed><title>A</title><entry><title>E</title><link href="https://exemplo.com/e"/><id>1</id></entry></feed>', 'https://exemplo.com/');
    assert.equal(atom.items[0].link, 'https://exemplo.com/e');
});

test('rss: pedido automático sem o segredo certo é recusado', async () => {
    const env = { RSS_HOOK_SECRET: 'x'.repeat(40) };
    let r = await rss.onRequestPost({ request: req({ cron: true }, { 'X-JB-Hook': 'errado' }), env });
    assert.equal(r.status, 401);
    r = await rss.onRequestPost({ request: req({ cron: true }, { 'X-JB-Hook': 'qualquer' }), env: {} });
    assert.equal(r.status, 503);
    assert.equal(calls.length, 0, 'não chama o banco');
});

test('rss: pedido automático sincroniza as fontes vencidas', async () => {
    const secret = 's'.repeat(43);
    routes = (url, init) => {
        if (url.endsWith('/rpc/rss_due')) { assert.equal(JSON.parse(init.body).p_secret, secret); return jsonRes([{ id: '00000000-0000-0000-0000-000000000001', url: 'https://exemplo.com/feed' }]); }
        if (url === 'https://exemplo.com/feed') return new Response('<rss><channel><title>T</title><item><title>I</title><link>https://exemplo.com/i</link></item></channel></rss>', { headers: { 'Content-Type': 'application/rss+xml' } });
        if (url.endsWith('/rpc/rss_store_hook')) { const b = JSON.parse(init.body); assert.equal(b.p_items.length, 1); return jsonRes(1); }
    };
    const r = await rss.onRequestPost({ request: req({ cron: true }, { 'X-JB-Hook': secret }), env: { RSS_HOOK_SECRET: secret } });
    const b = await r.json();
    assert.equal(r.status, 200);
    assert.deepEqual(b.synced, [{ id: '00000000-0000-0000-0000-000000000001', ok: true }]);
});

test('rss: painel sem login recebe 401', async () => {
    const r = await rss.onRequestPost({ request: req({ source: '00000000-0000-0000-0000-000000000001' }), env: {} });
    assert.equal(r.status, 401);
});

/* ---------- /api/verify ---------- */
const VENV = { TURNSTILE_SECRET: 't', CAPTCHA_HOOK_SECRET: 'c'.repeat(43) };
const JWT = 'Bearer aaa.bbb.ccc';

test('verify: sem as variáveis responde 501 (o navegador segue)', async () => {
    const r = await verify.onRequestPost({ request: req({ action: 'comment', token: 'x' }, { Authorization: JWT }), env: {} });
    assert.equal(r.status, 501);
});

test('verify: comentário exige conta; newsletter não', async () => {
    let r = await verify.onRequestPost({ request: req({ action: 'comment', token: 'x' }), env: VENV });
    assert.equal(r.status, 401);
    r = await verify.onRequestPost({ request: req({ action: 'newsletter', token: 'x', email: 'não é e-mail' }), env: VENV });
    assert.equal(r.status, 400);
});

test('verify: Turnstile recusado vira 403 e não chama o banco', async () => {
    routes = url => url.includes('turnstile') ? jsonRes({ success: false, 'error-codes': ['invalid-input-response'] }) : undefined;
    const r = await verify.onRequestPost({ request: req({ action: 'report', token: 'x' }, { Authorization: JWT }), env: VENV });
    assert.equal(r.status, 403);
    assert.ok(!calls.some(c => c.url.includes('/rest/v1/')));
});

test('verify: token de outra tela (ação diferente) é recusado', async () => {
    routes = url => url.includes('turnstile') ? jsonRes({ success: true, action: 'login' }) : undefined;
    const r = await verify.onRequestPost({ request: req({ action: 'comment', token: 'x' }, { Authorization: JWT }), env: VENV });
    assert.equal(r.status, 403);
});

test('verify: newsletter aprovada inscreve pela RPC com o segredo e a rede em hash', async () => {
    routes = (url, init) => {
        if (url.includes('turnstile')) return jsonRes({ success: true, action: 'newsletter' });
        if (url.endsWith('/rpc/newsletter_add')) {
            const b = JSON.parse(init.body);
            assert.equal(b.p_secret, VENV.CAPTCHA_HOOK_SECRET);
            assert.equal(b.p_email, 'leitor@exemplo.com');
            assert.match(b.p_client, /^cf:[0-9a-f]{32}$/);
            assert.ok(!('Authorization' in (init.headers || {})));
            return new Response(null, { status: 204 });
        }
    };
    const r = await verify.onRequestPost({ request: req({ action: 'newsletter', token: 'x', email: ' Leitor@Exemplo.com ' }, { 'CF-Connecting-IP': '203.0.113.7' }), env: VENV });
    assert.deepEqual(await r.json(), { ok: true, done: true });
});

test('verify: segredo diferente do Vault vira erro "config"', async () => {
    routes = url => {
        if (url.includes('turnstile')) return jsonRes({ success: true });
        if (url.endsWith('/rpc/captcha_grant')) return jsonRes({ message: 'sem permissão' }, 403);
        if (url.endsWith('/rpc/captcha_required')) return jsonRes(true);
    };
    const r = await verify.onRequestPost({ request: req({ action: 'comment', token: 'x' }, { Authorization: JWT }), env: VENV });
    assert.equal(r.status, 500);
    assert.equal((await r.json()).error, 'config');
});

test('verify GET diz se o segredo bate com o Vault', async () => {
    routes = (url, init) => url.endsWith('/rpc/hook_secret_matches') ? jsonRes(JSON.parse(init.body).p_secret === VENV.CAPTCHA_HOOK_SECRET) : undefined;
    assert.deepEqual(await (await verify.onRequestGet({ env: VENV })).json(), { configured: true, matches: true });
    assert.deepEqual(await (await verify.onRequestGet({ env: Object.assign({}, VENV, { CAPTCHA_HOOK_SECRET: 'outro' }) })).json(), { configured: true, matches: false });
    routes = () => jsonRes({}, 404);   // banco sem a migração 19
    assert.equal((await (await verify.onRequestGet({ env: VENV })).json()).matches, null);
});

/* ---------- /api/push ---------- */
test('push: sem os segredos responde 503; com segredo errado, 401', async () => {
    let r = await push.onRequestPost({ request: req({ subs: [] }), env: {} });
    assert.equal(r.status, 503);
    r = await push.onRequestPost({ request: req({ subs: [] }, { 'X-JB-Hook': 'errado' }), env: { PUSH_HOOK_SECRET: 'p'.repeat(43), VAPID_PRIVATE_KEY: 'k' } });
    assert.equal(r.status, 401);
});

test('push GET informa o que existe, sem revelar segredos', async () => {
    routes = () => jsonRes(true);
    const b = await (await push.onRequestGet({ env: { PUSH_HOOK_SECRET: 'p'.repeat(43), VAPID_PRIVATE_KEY: 'k' } })).json();
    assert.deepEqual(b, { configured: true, vapid: true, hook: true, matches: true });
    assert.ok(!JSON.stringify(b).includes('ppp'));
});
