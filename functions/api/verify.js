/* =====================================================================
   Jornal Brasileiro (JB) — /api/verify: CAPTCHA (Turnstile) conferido no servidor
   Comentários e denúncias. O navegador manda o token do Turnstile e a ação ('comment' | 'report')
   com o token da própria conta (Authorization: Bearer …). A Function confere o token na Cloudflare
   (siteverify, com a chave SECRETA) e, se passou, chama a RPC captcha_grant COM O TOKEN DA CONTA e o
   segredo compartilhado: o banco libera UM envio daquela ação, por 5 minutos (migração 12).
   O banco recusa comentário/denúncia sem essa liberação quando o segredo jb_captcha_hook_secret existe
   no Vault. Sem as variáveis abaixo a Function responde 501 e o navegador segue (o banco decide).
   Newsletter (migração 19): ação 'newsletter' com o e-mail, SEM conta. Passando no Turnstile, a Function
   inscreve o e-mail pela RPC newsletter_add (com o segredo e a rede do leitor em hash); com o CAPTCHA
   exigido, o banco recusa a inscrição feita direto na tabela.

   Variáveis (Cloudflare Pages > Settings > Variables and Secrets, como Secret):
     TURNSTILE_SECRET      chave secreta do widget Turnstile (a mesma do Supabase > Attack Protection)
     CAPTCHA_HOOK_SECRET   valor aleatório; o MESMO guardado no Vault como jb_captcha_hook_secret
   Opcional: SUPABASE_URL / SUPABASE_ANON_KEY (padrão: o projeto de assets/js/config.js).
   ===================================================================== */
const DEFAULT_SUPABASE_URL = 'https://cjzinwnyzcsxtwmgbcpo.supabase.co';
const DEFAULT_SUPABASE_KEY = 'sb_publishable_-FcYDCNnccpWU5FWIFiKkA_6Da70Hbn';
const ACTIONS = ['comment', 'report', 'newsletter'];

const json = (body, status) => new Response(JSON.stringify(body), {
    status: status || 200,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }
});

const supa = env => ({ base: String(env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/$/, ''), key: env.SUPABASE_ANON_KEY || DEFAULT_SUPABASE_KEY });

// Estado (sem segredos): o painel mostra se a verificação no servidor está pronta e (migração 19) se o
// CAPTCHA_HOOK_SECRET daqui é igual ao jb_captcha_hook_secret do Vault (matches: true/false; null = sem
// segredo válido no Vault ou sem resposta).
export async function onRequestGet({ env }) {
    const configured = !!(env.TURNSTILE_SECRET && env.CAPTCHA_HOOK_SECRET);
    let matches = null;
    if (env.CAPTCHA_HOOK_SECRET) {
        const { base, key } = supa(env);
        try {
            const r = await fetch(base + '/rest/v1/rpc/hook_secret_matches', { method: 'POST', headers: { apikey: key, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_kind: 'captcha', p_secret: env.CAPTCHA_HOOK_SECRET }) });
            if (r.ok) { const v = await r.json(); if (typeof v === 'boolean') matches = v; }
        } catch (e) { /* sem resposta: matches fica null */ }
    }
    return json({ configured, matches });
}

// Rede do leitor em hash (o banco limita as inscrições por rede sem guardar o IP)
async function clientKey(request) {
    const ip = request.headers.get('CF-Connecting-IP') || '';
    if (!ip) return '';
    const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('jb-rede:' + ip));
    return 'cf:' + [...new Uint8Array(d)].slice(0, 16).map(b => b.toString(16).padStart(2, '0')).join('');
}

export async function onRequestPost({ request, env }) {
    if (!env.TURNSTILE_SECRET || !env.CAPTCHA_HOOK_SECRET) return json({ ok: false, error: 'not-configured' }, 501);
    let body;
    try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'bad-request' }, 400); }
    const action = String((body && body.action) || ''), token = String((body && body.token) || '');
    if (!ACTIONS.includes(action) || !token || token.length > 2048) return json({ ok: false, error: 'bad-request' }, 400);
    const auth = request.headers.get('Authorization') || '';
    const email = String((body && body.email) || '').trim().toLowerCase();
    if (action === 'newsletter') {
        if (email.length > 200 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ ok: false, error: 'email' }, 400);
    } else if (!/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(auth)) return json({ ok: false, error: 'login' }, 401);

    // 1. Token do Turnstile (vale uma vez; a Cloudflare recusa repetido ou vencido)
    const form = new FormData();
    form.append('secret', env.TURNSTILE_SECRET);
    form.append('response', token);
    const ip = request.headers.get('CF-Connecting-IP');
    if (ip) form.append('remoteip', ip);
    let check;
    try {
        const r = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', { method: 'POST', body: form });
        check = await r.json();
    } catch (e) {
        console.warn('Turnstile sem resposta', e);
        return json({ ok: false, error: 'captcha-unavailable' }, 502);
    }
    if (!check || !check.success) return json({ ok: false, error: 'captcha', codes: (check && check['error-codes']) || [] }, 403);
    // O widget declara a ação (data-action): um token de outra tela não serve aqui
    if (check.action && check.action !== action) return json({ ok: false, error: 'captcha' }, 403);

    const { base, key } = supa(env);
    if (action === 'newsletter') return newsletter(base, key, env, email, await clientKey(request));

    // 2. Liberação no banco, em nome da conta (o banco confere o token da conta e o segredo)
    try {
        const r = await fetch(base + '/rest/v1/rpc/captcha_grant', {
            method: 'POST',
            headers: { apikey: key, Authorization: auth, 'Content-Type': 'application/json' },
            body: JSON.stringify({ p_secret: env.CAPTCHA_HOOK_SECRET, p_action: action })
        });
        if (r.ok) return json({ ok: true });
        const t = await r.text();
        console.warn('captcha_grant recusado', r.status, t.slice(0, 200));
        if (r.status === 404) return json({ ok: false, error: 'not-configured' }, 501);   // banco sem a migração 12
        // Segredo ainda não guardado no Vault: o banco não exige o CAPTCHA, então o envio segue
        const req = await fetch(base + '/rest/v1/rpc/captcha_required', { method: 'POST', headers: { apikey: key, Authorization: auth, 'Content-Type': 'application/json' }, body: '{}' })
            .then(x => x.ok ? x.json() : null).catch(() => null);
        if (req === false) return json({ ok: true, skipped: true });
        // 'sem permissão' com o token da conta válido (token vencido dá 401) = CAPTCHA_HOOK_SECRET daqui
        // diferente do jb_captcha_hook_secret do Vault (ou deploy feito antes de trocar o valor)
        if (r.status === 403 && /sem permiss/.test(t)) {
            console.error('JB captcha: CAPTCHA_HOOK_SECRET diferente de jb_captcha_hook_secret no Vault (ver docs/DEPLOY.md, passo 7)');
            return json({ ok: false, error: 'config' }, 500);
        }
        return json({ ok: false, error: /muitas/.test(t) ? 'rate' : 'denied' }, r.status === 401 ? 401 : 403);
    } catch (e) {
        console.warn('Supabase sem resposta', e);
        return json({ ok: false, error: 'unavailable' }, 502);
    }
}

// Newsletter: inscreve pelo banco com o segredo. Sem a migração 19 (404) o navegador grava direto.
async function newsletter(base, key, env, email, client) {
    const headers = { apikey: key, 'Content-Type': 'application/json' };
    try {
        const r = await fetch(base + '/rest/v1/rpc/newsletter_add', { method: 'POST', headers, body: JSON.stringify({ p_secret: env.CAPTCHA_HOOK_SECRET, p_email: email, p_client: client }) });
        if (r.ok) return json({ ok: true, done: true });
        const t = await r.text();
        console.warn('newsletter_add recusado', r.status, t.slice(0, 200));
        if (r.status === 404) return json({ ok: false, error: 'not-configured' }, 501);
        if (/muitas/.test(t)) return json({ ok: false, error: 'rate' }, 429);
        if (r.status === 403 && /sem permiss/.test(t)) {
            // Segredo ausente no Vault e CAPTCHA não exigido: o navegador grava direto (o banco aceita)
            const req = await fetch(base + '/rest/v1/rpc/captcha_required', { method: 'POST', headers, body: '{}' }).then(x => x.ok ? x.json() : null).catch(() => null);
            if (req === false) return json({ ok: true, skipped: true });
            console.error('JB captcha: CAPTCHA_HOOK_SECRET diferente de jb_captcha_hook_secret no Vault (ver docs/DEPLOY.md, passo 7)');
            return json({ ok: false, error: 'config' }, 500);
        }
        return json({ ok: false, error: 'denied' }, 403);
    } catch (e) {
        console.warn('Supabase sem resposta', e);
        return json({ ok: false, error: 'unavailable' }, 502);
    }
}
