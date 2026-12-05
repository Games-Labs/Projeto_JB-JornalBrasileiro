/* =========================================================
   Cloudflare Pages Function: /api/ext — ponte com cache para os serviços externos.

   O navegador do leitor chama só o JB; esta Function consulta o serviço e guarda a resposta no
   cache da Cloudflare pelo tempo de TTL. Vantagens: o IP do leitor não chega ao serviço, milhares
   de leitores reaproveitam a mesma consulta (não estoura limite de uso) e a CSP do site continua
   com connect-src 'self'. Só os endereços abaixo são aceitos (nada de proxy aberto).

   ?src=weather&lat=&lon=     Open-Meteo, previsão (15 min)
   ?src=capitals              Open-Meteo, tempo agora nas 12 maiores capitais, numa consulta só (15 min)
   ?src=geocode&q=            Open-Meteo, busca de cidades (1 dia)
   ?src=cep&cep=              ViaCEP (7 dias)
   ?src=rates                 AwesomeAPI, câmbio e criptomoedas (5 min)
   ?src=ptax                  Banco Central (PTAX), dólar comercial oficial: a cotação mais recente dos
                              últimos 10 dias, numa consulta só (fim de semana e feriado caem no último
                              dia útil; nada de repetir pedidos dia a dia) (30 min)
   ?src=football&league=&when=past|next   TheSportsDB, jogos (10 min)
   ?src=table&league=&season= TheSportsDB, classificação (1 h)
   ?src=league&league=        TheSportsDB, dados da competição (1 dia)
   ?src=history&day=MM-DD     Wikipédia, "Neste dia" (12 h)

   Variáveis opcionais (segredos da Cloudflare, nunca no repositório):
     THESPORTSDB_KEY  chave paga da TheSportsDB; sem ela usa a chave pública de teste "123", que
                      devolve uma amostra reduzida.
     AWESOMEAPI_KEY   chave gratuita da AwesomeAPI (awesomeapi.com.br, 100 mil pedidos/mês), enviada
                      no cabeçalho x-api-key. Sem ela a AwesomeAPI recusa (429) os IPs compartilhados
                      da Cloudflare quase sempre, e as cotações caem na reserva abaixo.
   A mesma lista de fontes, no navegador, está em assets/js/storage.js (extDirect), usada quando o
   site é aberto sem as Functions.

   Reservas (RESERVE), tentadas quando a fonte principal falha, já no formato da principal e com
   _jb.source dizendo de onde vieram:
     rates  Currency API de Fawaz Ahmed (cdn.jsdelivr.net, espelho em currency-api.pages.dev):
            referência diária das 13 moedas, sem compra/venda separadas nem máxima/mínima; a variação
            é calculada contra a referência anterior publicada (até 3 dias antes; _jb.prevDate).
            As 5 criptomoedas vêm, quando possível, do Mercado Bitcoin (api.mercadobitcoin.net, tempo real,
            com compra/venda, máxima/mínima e variação desde a abertura de 24 h; linha com src: 'mb').
            Testado de dentro do Cloudflare (05/12/2026): AwesomeAPI 429 sem chave, Banco Central 403,
            Currency API e Mercado Bitcoin 200.
     ptax   par USD-BRLPTAX da AwesomeAPI (a mesma PTAX do Banco Central, repassada por ela). O
            Banco Central (Olinda) responde 403 aos IPs da Cloudflare.
   Tudo falhou: entrega a última resposta boa (guardada por STALE_TTL), marcada com X-JB-Stale, e
   segura novas tentativas por RETRY_TTL para não insistir a cada leitor.
   ========================================================= */
const TTL = { weather: 900, capitals: 900, geocode: 86400, cep: 604800, rates: 300, ptax: 1800, football: 600, table: 3600, league: 86400, history: 43200 };
const STALE_TTL = 86400 * 2, RETRY_TTL = 60;
const LEAGUES = ['4351', '4404', '4725', '4501', '4724'];
// Mesma ordem de Ext.CAPITALS em assets/js/storage.js
const CAPITALS = [[-23.55,-46.63],[-22.91,-43.17],[-15.78,-47.93],[-12.97,-38.5],[-3.72,-38.54],[-19.92,-43.94],[-3.12,-60.02],[-25.43,-49.27],[-8.05,-34.88],[-30.03,-51.23],[-1.46,-48.49],[-16.69,-49.25]];
const RATE_PAIRS = ['USD-BRL', 'EUR-BRL', 'GBP-BRL', 'ARS-BRL', 'JPY-BRL', 'CNY-BRL', 'CAD-BRL', 'CHF-BRL', 'BTC-BRL', 'ETH-BRL', 'LTC-BRL', 'XRP-BRL', 'DOGE-BRL'];
const UA = 'JornalBrasileiro/1.0 (projeto academico; site jornalbrasileiro.pages.dev)';
const AWESOME = 'https://economia.awesomeapi.com.br/json/last/';
const FETCH_TIMEOUT = 6000;
const awesomeHeaders = env => /^[A-Za-z0-9_-]{8,128}$/.test((env && env.AWESOMEAPI_KEY) || '') ? { 'x-api-key': env.AWESOMEAPI_KEY } : {};

// PTAX: datas no formato MM-DD-AAAA, no fuso de Brasília. Mesma regra em assets/js/storage.js.
function ptaxUrl(now) {
    const day = ms => { const d = new Date(ms).toLocaleDateString('en-CA', { timeZone: 'America/Sao_Paulo' }).split('-'); return d[1] + '-' + d[2] + '-' + d[0]; };
    return "https://olinda.bcb.gov.br/olinda/servico/PTAX/versao/v1/odata/CotacaoDolarPeriodo(dataInicial=@dataInicial,dataFinalCotacao=@dataFinalCotacao)?@dataInicial='" +
        day(now - 10 * 86400000) + "'&@dataFinalCotacao='" + day(now) + "'&$format=json&$orderby=dataHoraCotacao%20desc&$top=1&$select=cotacaoCompra,cotacaoVenda,dataHoraCotacao";
}

function target(src, p, env) {
    const num = (v, lo, hi) => { if (v === undefined || String(v).trim() === '') return null; v = Number(v); return isFinite(v) && v >= lo && v <= hi ? Math.round(v * 100) / 100 : null; };
    if (src === 'weather') {
        const lat = num(p.lat, -90, 90), lon = num(p.lon, -180, 180);
        return lat === null || lon === null ? '' : 'https://api.open-meteo.com/v1/forecast?latitude=' + lat + '&longitude=' + lon +
            '&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=6';
    }
    if (src === 'capitals') return 'https://api.open-meteo.com/v1/forecast?latitude=' + CAPITALS.map(c => c[0]).join(',') + '&longitude=' + CAPITALS.map(c => c[1]).join(',') +
        '&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&forecast_days=1&timezone=auto';
    if (src === 'geocode') { const q = String(p.q || '').trim().slice(0, 60); return q.length < 2 ? '' : 'https://geocoding-api.open-meteo.com/v1/search?count=8&language=pt&format=json&name=' + encodeURIComponent(q); }
    if (src === 'cep') { const c = String(p.cep || '').replace(/\D/g, ''); return c.length === 8 ? 'https://viacep.com.br/ws/' + c + '/json/' : ''; }
    if (src === 'rates') return AWESOME + RATE_PAIRS.join(',');
    if (src === 'ptax') return ptaxUrl(Date.now());
    if (src === 'football' || src === 'table' || src === 'league') {
        const id = String(p.league || '');
        if (!LEAGUES.includes(id)) return '';
        const key = /^[A-Za-z0-9]{1,40}$/.test((env && env.THESPORTSDB_KEY) || '') ? env.THESPORTSDB_KEY : '123';
        const base = 'https://www.thesportsdb.com/api/v1/json/' + key + '/';
        if (src === 'table') { const s = String(p.season || new Date().getFullYear()).replace(/[^0-9-]/g, '').slice(0, 9); return s ? base + 'lookuptable.php?l=' + id + '&s=' + s : ''; }
        if (src === 'league') return base + 'lookupleague.php?id=' + id;
        return base + (p.when === 'next' ? 'eventsnextleague.php' : 'eventspastleague.php') + '?id=' + id;
    }
    if (src === 'history') {
        const m = /^(\d{2})-(\d{2})$/.exec(String(p.day || ''));
        return m && +m[1] >= 1 && +m[1] <= 12 && +m[2] >= 1 && +m[2] <= 31 ? 'https://pt.wikipedia.org/api/rest_v1/feed/onthisday/events/' + m[1] + '/' + m[2] : '';
    }
    return '';
}

const json = (obj, status, cache) => new Response(JSON.stringify(obj), { status, headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': cache || 'no-store' } });

// Busca um endereço e devolve o JSON (já conferido) e o texto; erro com o motivo em português
async function getJSON(url, headers, check) {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), FETCH_TIMEOUT);
    try {
        const r = await fetch(url, { headers: Object.assign({ Accept: 'application/json', 'User-Agent': UA, 'Api-User-Agent': UA }, headers || {}), signal: ctrl.signal });
        if (!r.ok) throw new Error('o serviço respondeu ' + r.status);
        let body = await r.text();
        if (body.length > 1500000) throw new Error('resposta grande demais');
        if (!body.trim()) body = '{}';   // TheSportsDB responde vazio quando não há dados (ex.: tabela de copa)
        let data;
        try { data = JSON.parse(body); } catch (e) { throw new Error('resposta sem os dados esperados'); }
        if (check && !check(data)) throw new Error('resposta sem os dados esperados');
        return { data, body };
    } catch (e) {
        throw new Error(e && e.name === 'AbortError' ? 'o serviço demorou demais' : (e && e.message) || 'serviço indisponível');
    } finally { clearTimeout(timer); }
}

/* Reserva das cotações: Currency API (Fawaz Ahmed), referência diária. Os valores vêm como "1 real
   vale X da moeda"; aqui viram "1 moeda vale R$ Y", no formato da AwesomeAPI (bid). */
const FAWAZ = tag => ['https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@' + tag + '/v1/currencies/brl.json', 'https://' + tag + '.currency-api.pages.dev/v1/currencies/brl.json'];
const fawazOk = d => d && d.brl && typeof d.brl === 'object' && /^\d{4}-\d{2}-\d{2}$/.test(String(d.date || ''));
async function fawaz(tag) {
    let why = '';
    for (const url of FAWAZ(tag)) { try { return (await getJSON(url, null, fawazOk)).data; } catch (e) { why = e.message; } }
    throw new Error(why);
}
const CRYPTO = ['BTC', 'ETH', 'LTC', 'XRP', 'DOGE'];
const MB = 'https://api.mercadobitcoin.net/api/v4/tickers?symbols=' + CRYPTO.map(c => c + '-BRL').join(',');
const RESERVE = {
    async rates() {
        const mbP = getJSON(MB, null, d => Array.isArray(d)).then(r => r.data).catch(() => []);   // criptos em tempo real (opcional)
        const now = await fawaz('latest');
        // Variação contra a referência anterior publicada (a fonte às vezes pula um dia); sem ela, fica sem variação
        let prev = null;
        for (let k = 1; k <= 3 && !prev; k++) prev = await fawaz(new Date(Date.parse(now.date + 'T12:00:00Z') - k * 86400000).toISOString().slice(0, 10)).catch(() => null);
        const out = {};
        RATE_PAIRS.forEach(pair => {
            const code = pair.split('-')[0], k = code.toLowerCase(), r = Number(now.brl[k]);
            if (!(r > 0)) return;
            const bid = 1 / r, pr = prev ? Number(prev.brl[k]) : 0;
            out[code + 'BRL'] = { code, codein: 'BRL', bid: String(bid), ask: null, high: null, low: null, pctChange: pr > 0 ? String((bid / (1 / pr) - 1) * 100) : null, timestamp: null };
        });
        (await mbP).forEach(t => {
            const code = String((t && t.pair) || '').split('-')[0], last = Number(t && t.last), open = Number(t && t.open);
            if (!CRYPTO.includes(code) || !(last > 0) || !(Number(t.buy) > 0) || !(Number(t.sell) > 0)) return;
            out[code + 'BRL'] = { code, codein: 'BRL', bid: String(t.buy), ask: String(t.sell), high: String(t.high), low: String(t.low), pctChange: open > 0 ? String((last / open - 1) * 100) : null, timestamp: null, src: 'mb' };
        });
        out._jb = { source: 'fawaz', date: now.date, prevDate: prev ? prev.date : null };
        return out;
    },
    async ptax(env) {
        const { data } = await getJSON(AWESOME + 'USD-BRLPTAX', awesomeHeaders(env), d => d && d.USDBRLPTAX && Number(d.USDBRLPTAX.ask) > 0);
        const q = data.USDBRLPTAX;
        return { value: [{ cotacaoCompra: Number(q.bid), cotacaoVenda: Number(q.ask), dataHoraCotacao: String(q.create_date || '') }], _jb: { source: 'awesomeapi' } };
    }
};

export async function onRequestGet({ request, env, waitUntil }) {
    const url = new URL(request.url);
    const p = Object.fromEntries(url.searchParams);
    const src = String(p.src || '');
    const up = target(src, p, env);
    if (!up) return json({ error: 'pedido inválido' }, 400);
    // Chave do cache: o endereço do serviço (pedidos iguais de leitores diferentes caem no mesmo item)
    const cacheKey = new Request(url.origin + '/__jb_ext_cache/' + encodeURIComponent(up.replace(/\/json\/[^/]+\//, '/json/k/')));
    // Cópia de reserva (a PTAX muda de endereço todo dia: a reserva é por fonte)
    const staleKey = new Request(url.origin + '/__jb_ext_stale/' + (src === 'ptax' ? 'ptax' : encodeURIComponent(up.replace(/\/json\/[^/]+\//, '/json/k/'))));
    const cache = caches.default;
    const hit = await cache.match(cacheKey);
    if (hit) return hit;
    let body = '', why = '';
    try {
        body = (await getJSON(up, src === 'rates' ? awesomeHeaders(env) : null, d => valid(src, d))).body;
    } catch (e) { why = e.message; }
    if (why && RESERVE[src]) {
        try {
            const data = await RESERVE[src](env);
            if (!valid(src, data)) throw new Error('resposta sem os dados esperados');
            console.warn('JB ext: ' + src + ': ' + why + '; usando a reserva');
            body = JSON.stringify(data); why = '';
        } catch (e) { why += '; reserva: ' + e.message; }
    }
    if (why) {
        console.warn('JB ext: ' + src + ': ' + why);
        const old = await cache.match(staleKey);
        if (!old) return json({ error: why }, 502, 'public, max-age=' + RETRY_TTL);
        const copy = new Response(old.body, { headers: old.headers });
        copy.headers.set('X-JB-Stale', '1');
        copy.headers.set('Cache-Control', 'public, max-age=' + RETRY_TTL);
        waitUntil(cache.put(cacheKey, copy.clone()));   // não tenta de novo antes de RETRY_TTL
        return copy;
    }
    const ttl = TTL[src] || 600;
    const headers = { 'Content-Type': 'application/json; charset=utf-8', 'X-JB-Fetched': new Date().toUTCString(), 'X-Content-Type-Options': 'nosniff' };
    const res = new Response(body, { headers: Object.assign({ 'Cache-Control': 'public, max-age=' + ttl }, headers) });
    waitUntil(cache.put(cacheKey, res.clone()));
    waitUntil(cache.put(staleKey, new Response(body, { headers: Object.assign({ 'Cache-Control': 'public, max-age=' + STALE_TTL }, headers) })));
    return res;
}

// Confere o formato antes de guardar (resposta de erro com status 200 não vira "cópia boa")
function valid(src, d) {
    if (!d || typeof d !== 'object') return false;
    if (src === 'rates') return !!(d.USDBRL && isFinite(Number(d.USDBRL.bid)));
    if (src === 'ptax') return Array.isArray(d.value) && d.value.length > 0 && isFinite(Number(d.value[0].cotacaoVenda)) && Number(d.value[0].cotacaoVenda) > 0;
    return true;
}
