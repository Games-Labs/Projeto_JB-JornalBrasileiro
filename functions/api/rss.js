/* =====================================================================
   Jornal Brasileiro (JB) — /api/rss: sincroniza UMA fonte RSS/Atom aprovada
   Chamada pelo painel (coordenação) com o token da própria conta: POST { source: "<uuid>" }.
   1. Lê a fonte pela RPC rss_sources_admin (o banco confere se quem chama é coordenador/admin).
   2. Só segue se a fonte estiver APROVADA por um administrador e ativa.
   3. Baixa o feed com limites: só https, sem endereços internos, no máximo 3 redirecionamentos
      (cada um conferido de novo), 8 s e 1,5 MB.
   4. Lê título, link, resumo (texto puro), autor e data de cada item e grava pela RPC rss_store,
      que confere tudo de novo (texto puro, links http/https, tamanhos) e guarda só os 100 últimos.
   Nada do feed vira HTML no site: o JB mostra só o título, o resumo em texto e o link para a origem.
   Opcional: SUPABASE_URL / SUPABASE_ANON_KEY (padrão: o projeto de assets/js/config.js).
   ===================================================================== */
const DEFAULT_SUPABASE_URL = 'https://cjzinwnyzcsxtwmgbcpo.supabase.co';
const DEFAULT_SUPABASE_KEY = 'sb_publishable_-FcYDCNnccpWU5FWIFiKkA_6Da70Hbn';
const MAX_BYTES = 1.5 * 1024 * 1024, TIMEOUT_MS = 8000, MAX_REDIRECTS = 3, MAX_ITEMS = 30;
// Prazo total da busca (todos os redirecionamentos + download do corpo): um servidor que mande o feed
// aos poucos não segura a Function além disso
const TOTAL_MS = 15000;

const json = (body, status) => new Response(JSON.stringify(body), {
    status: status || 200,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }
});

/* ---------- Endereços permitidos ---------- */
// Recusa IPs literais de rede interna/reservada e nomes locais. (Os Workers já não alcançam a rede
// interna da Cloudflare, mas a regra fica explícita e vale também no `wrangler pages dev`.)
function privateV4(h) {
    const m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(h);
    if (!m) return false;
    const [a, b] = [+m[1], +m[2]];
    return a === 0 || a === 10 || a === 127 || a >= 224 || (a === 100 && b >= 64 && b <= 127) || (a === 169 && b === 254) ||
        (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || (a === 192 && b === 0) || (a === 198 && (b === 18 || b === 19));
}
export function allowedUrl(raw) {
    let u;
    try { u = new URL(raw); } catch (e) { return null; }
    if (u.protocol !== 'https:' || u.username || u.password || (u.port && u.port !== '443')) return null;
    const h = u.hostname.toLowerCase().replace(/\.$/, '');
    if (!h.includes('.') || /(^|\.)(localhost|local|internal|intranet|lan|home|corp)$/.test(h)) return null;
    if (h.startsWith('[') || h.includes(':')) return null;            // IPv6 literal: nunca
    if (/^[\d.]+$/.test(h) && (privateV4(h) || !/^\d{1,3}(\.\d{1,3}){3}$/.test(h))) return null;
    if (/^0x|^\d+$/.test(h)) return null;                              // formas numéricas disfarçadas
    return u;
}

export async function fetchFeed(raw) {
    let url = allowedUrl(raw);
    if (!url) throw new Error('endereço não permitido');
    const deadline = Date.now() + TOTAL_MS;
    const slow = new Error('o feed demorou demais para responder');
    for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
        const left = deadline - Date.now();
        if (left <= 0) throw slow;
        // O limite vale até o corpo terminar de chegar (antes, parava de contar ao receber os cabeçalhos)
        const ctrl = new AbortController(), t = setTimeout(() => ctrl.abort(), Math.min(TIMEOUT_MS, left));
        try {
            let r;
            try {
                r = await fetch(url.href, { redirect: 'manual', signal: ctrl.signal, headers: { Accept: 'application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.8', 'User-Agent': 'JB-RSS/1.0 (+portal academico)' } });
            } catch (e) { throw ctrl.signal.aborted ? slow : e; }
            if (r.status >= 300 && r.status < 400) {
                const next = r.headers.get('Location');
                url = next ? allowedUrl(new URL(next, url).href) : null;
                if (!url) throw new Error('redirecionamento não permitido');
                continue;
            }
            if (!r.ok) throw new Error('o servidor do feed respondeu ' + r.status);
            const len = Number(r.headers.get('Content-Length') || 0);
            if (len > MAX_BYTES) throw new Error('feed grande demais');
            const reader = r.body.getReader(), parts = [];
            let size = 0;
            for (;;) {
                let chunk;
                try { chunk = await reader.read(); } catch (e) { throw ctrl.signal.aborted ? slow : e; }
                if (chunk.done) break;
                size += chunk.value.length;
                if (size > MAX_BYTES) { try { reader.cancel(); } catch (e) { } throw new Error('feed grande demais'); }
                parts.push(chunk.value);
            }
            const buf = new Uint8Array(size);
            let o = 0; parts.forEach(p => { buf.set(p, o); o += p.length; });
            const head = new TextDecoder('latin1').decode(buf.slice(0, 200));
            const enc = (/encoding=["']([\w-]+)["']/i.exec(head) || [])[1] || 'utf-8';
            let text;
            try { text = new TextDecoder(enc.toLowerCase()).decode(buf); } catch (e) { text = new TextDecoder('utf-8').decode(buf); }
            return { text, url: url.href };
        } finally { clearTimeout(t); }
    }
    throw new Error('redirecionamentos demais');
}

/* ---------- Leitura tolerante de RSS 2.0 / Atom (sem DOM: os Workers não têm DOMParser) ---------- */
const ENT = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };
function decode(s) {
    return String(s || '').replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e) => {
        if (e[0] === '#') { const n = e[1] === 'x' || e[1] === 'X' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10); return n > 0 && n < 0x110000 ? String.fromCodePoint(n) : ''; }
        return ENT[e.toLowerCase()] !== undefined ? ENT[e.toLowerCase()] : m;
    });
}
const cdata = s => String(s || '').replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1');
// Texto puro: tira CDATA, tags (inclusive script/style com o conteúdo), entidades e espaços repetidos
export function plain(s) {
    let t = cdata(s);
    if (/&lt;/i.test(t) && !/</.test(t)) t = decode(t);                 // HTML escapado dentro do XML
    t = t.replace(/<(script|style)[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]*>/g, ' ');
    return decode(t).replace(/[\u0000-\u001f\u007f]+/g, ' ').replace(/\s+/g, ' ').trim();
}
const tag = (block, names) => {
    for (const n of names) {
        const m = new RegExp('<' + n + '(?:\\s[^>]*)?>([\\s\\S]*?)</' + n + '>', 'i').exec(block);
        if (m) return m[1];
    }
    return '';
};
function atomLink(block) {
    const links = block.match(/<link\b[^>]*>/gi) || [];
    let best = '';
    for (const l of links) {
        const href = (/\bhref\s*=\s*["']([^"']+)["']/i.exec(l) || [])[1];
        const rel = (/\brel\s*=\s*["']([^"']+)["']/i.exec(l) || [])[1] || 'alternate';
        if (href && rel === 'alternate') return decode(href);
        if (href && !best) best = decode(href);
    }
    return best;
}
const httpUrl = (s, base) => { try { const u = new URL(String(s || '').trim(), base); return /^https?:$/.test(u.protocol) && !u.username && !u.password ? u.href : ''; } catch (e) { return ''; } };
const isoDate = s => { const d = new Date(plain(s)); return isNaN(d) ? null : d.toISOString(); };

export function parseFeed(xml, base) {
    const isAtom = /<feed[\s>]/i.test(xml) && !/<rss[\s>]/i.test(xml);
    const blocks = xml.match(isAtom ? /<entry[\s>][\s\S]*?<\/entry>/gi : /<item[\s>][\s\S]*?<\/item>/gi) || [];
    const channel = isAtom ? xml : (tag(xml, ['channel']) || xml);
    const title = plain(tag(channel.replace(/<(item|entry)[\s>][\s\S]*?<\/\1>/gi, ''), ['title'])).slice(0, 200);
    const items = [];
    for (const b of blocks.slice(0, MAX_ITEMS)) {
        const t = plain(tag(b, ['title'])).slice(0, 300);
        const link = httpUrl(isAtom ? atomLink(b) : (plain(tag(b, ['link'])) || atomLink(b)), base);
        if (!t || !link) continue;
        const guid = plain(tag(b, isAtom ? ['id'] : ['guid'])).slice(0, 500) || link;
        let summary = plain(tag(b, isAtom ? ['summary', 'content'] : ['description', 'content:encoded', 'summary']));
        if (summary.length > 600) summary = summary.slice(0, 597).replace(/\s+\S*$/, '') + '…';
        const author = plain(isAtom ? tag(tag(b, ['author']), ['name']) : tag(b, ['dc:creator', 'author'])).slice(0, 150);
        const published = isoDate(tag(b, isAtom ? ['published', 'updated'] : ['pubDate', 'dc:date', 'published']));
        items.push({ guid, title: t, link, summary, author, published });
    }
    return { title, items };
}

/* ---------- Rota ---------- */
export async function onRequestPost({ request, env }) {
    const auth = request.headers.get('Authorization') || '';
    if (!/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(auth)) return json({ ok: false, error: 'Entre na sua conta.' }, 401);
    let body;
    try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'Pedido inválido.' }, 400); }
    const id = String((body && body.source) || '');
    if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ ok: false, error: 'Fonte inválida.' }, 400);

    const base = String(env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/$/, '');
    const key = env.SUPABASE_ANON_KEY || DEFAULT_SUPABASE_KEY;
    const rpc = (fn, args) => fetch(base + '/rest/v1/rpc/' + fn, { method: 'POST', headers: { apikey: key, Authorization: auth, 'Content-Type': 'application/json' }, body: JSON.stringify(args || {}) });

    const list = await rpc('rss_sources_admin').catch(() => null);
    if (!list || !list.ok) return json({ ok: false, error: 'Sem permissão (só coordenação e administração, com a verificação em duas etapas).' }, 403);
    const src = (await list.json()).find(s => s.id === id);
    if (!src) return json({ ok: false, error: 'Fonte não encontrada.' }, 404);
    if (src.status !== 'aprovada' || !src.active) return json({ ok: false, error: 'A fonte precisa estar aprovada por um administrador e ativa.' }, 409);

    let feed, error = '';
    try {
        const r = await fetchFeed(src.url);
        feed = parseFeed(r.text, r.url);
        if (!feed.items.length) error = 'nenhum item reconhecido (o endereço é mesmo de um feed RSS/Atom?)';
    } catch (e) {
        error = e && e.name === 'AbortError' ? 'o feed demorou demais para responder' : String((e && e.message) || 'falha ao baixar o feed');
    }
    const store = await rpc('rss_store', { p_id: id, p_items: error ? [] : feed.items, p_title: feed ? feed.title : '', p_error: error.slice(0, 300) }).catch(() => null);
    if (!store || !store.ok) return json({ ok: false, error: 'O banco recusou a gravação.' }, 502);
    if (error) return json({ ok: false, error: 'Não foi possível ler o feed: ' + error + '.' }, 422);
    return json({ ok: true, stored: await store.json() });
}
