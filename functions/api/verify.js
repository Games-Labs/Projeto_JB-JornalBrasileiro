/* =====================================================================
   Jornal Brasileiro (JB) — /api/verify: CAPTCHA (Turnstile) conferido no servidor
   Comentários e denúncias. O navegador manda o token do Turnstile e a ação ('comment' | 'report')
   com o token da própria conta (Authorization: Bearer …). A Function confere o token na Cloudflare
   (siteverify, com a chave SECRETA) e, se passou, chama a RPC captcha_grant COM O TOKEN DA CONTA e o
   segredo compartilhado: o banco libera UM envio daquela ação, por 5 minutos (migração 12).
   O banco recusa comentário/denúncia sem essa liberação quando o segredo jb_captcha_hook_secret existe
   no Vault. Sem as variáveis abaixo a Function responde 501 e o navegador segue (o banco decide).

   Variáveis (Cloudflare Pages > Settings > Variables and Secrets, como Secret):
     TURNSTILE_SECRET      chave secreta do widget Turnstile (a mesma do Supabase > Attack Protection)
     CAPTCHA_HOOK_SECRET   valor aleatório; o MESMO guardado no Vault como jb_captcha_hook_secret
   Opcional: SUPABASE_URL / SUPABASE_ANON_KEY (padrão: o projeto de assets/js/config.js).
   ===================================================================== */
const DEFAULT_SUPABASE_URL = 'https://cjzinwnyzcsxtwmgbcpo.supabase.co';
const DEFAULT_SUPABASE_KEY = 'sb_publishable_-FcYDCNnccpWU5FWIFiKkA_6Da70Hbn';
const ACTIONS = ['comment', 'report'];

const json = (body, status) => new Response(JSON.stringify(body), {
    status: status || 200,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }
});

// Estado (sem segredos): o painel mostra se a verificação no servidor está pronta
export function onRequestGet({ env }) {
    return json({ configured: !!(env.TURNSTILE_SECRET && env.CAPTCHA_HOOK_SECRET) });
}

export async function onRequestPost({ request, env }) {
    if (!env.TURNSTILE_SECRET || !env.CAPTCHA_HOOK_SECRET) return json({ ok: false, error: 'not-configured' }, 501);
    const auth = request.headers.get('Authorization') || '';
    if (!/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(auth)) return json({ ok: false, error: 'login' }, 401);
    let body;
    try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'bad-request' }, 400); }
    const action = String((body && body.action) || ''), token = String((body && body.token) || '');
    if (!ACTIONS.includes(action) || !token || token.length > 2048) return json({ ok: false, error: 'bad-request' }, 400);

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

    // 2. Liberação no banco, em nome da conta (o banco confere o token da conta e o segredo)
    const base = String(env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/$/, '');
    const key = env.SUPABASE_ANON_KEY || DEFAULT_SUPABASE_KEY;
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
