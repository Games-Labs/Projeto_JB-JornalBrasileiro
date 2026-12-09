// =====================================================================
// JB — Auditoria automática de acessibilidade (baseada nos critérios WCAG 2.1 AA que dá para
// conferir por máquina). Não substitui o teste com leitor de tela e teclado.
// Para cada página, nos temas claro, escuro e alto contraste, confere:
//   1.1.1 imagens sem alt · 1.3.1 campos sem rótulo, títulos pulando nível, mais de um h1, sem <main>
//   1.4.3 contraste do texto (4,5:1; 3:1 para texto grande) · 2.4.4/4.1.2 links e botões sem nome
//   3.1.1 <html lang> · 4.1.1 ids repetidos · iframes sem title
// Uso: node tests/browser/a11y.mjs [página ...]   (sai com 1 se houver problema)
// =====================================================================
import { startServer, startChrome, openTab, sleep } from './lib.mjs';

const pages = process.argv.slice(2).length ? process.argv.slice(2) : ['index.html', 'pages/noticias.html', 'pages/politica.html', 'pages/noticia.html',
    'pages/educa.html', 'pages/sobre.html', 'pages/denuncias.html', 'pages/login.html', 'pages/arquivo.html', 'pages/autor.html', 'pages/institucional.html',
    'pages/tempo.html', 'pages/cotacoes.html', 'pages/futebol.html', 'pages/central.html', 'pages/tag.html', 'pages/seguranca.html'];
const THEMES = { claro: {}, escuro: { 'data-bs-theme': 'dark' }, 'alto contraste': { 'data-contrast': 'high' } };

// Roda dentro da página: devolve a lista de problemas
const AUDIT = `(() => {
  const out = [];
  const vis = el => { const r = el.getBoundingClientRect(), s = getComputedStyle(el); return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none' && !el.closest('[hidden],[aria-hidden="true"]'); };
  const who = el => el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + (el.classList.length ? '.' + [...el.classList].slice(0, 2).join('.') : '');
  const name = el => (el.getAttribute('aria-label') || '').trim() || (el.getAttribute('aria-labelledby') || '').split(/\\s+/).map(i => (document.getElementById(i) || {}).textContent || '').join(' ').trim()
      || (el.textContent || '').trim() || (el.getAttribute('title') || '').trim() || [...el.querySelectorAll('img[alt]')].map(i => i.alt).join(' ').trim()
      || [...el.querySelectorAll('svg title')].map(t => t.textContent).join(' ').trim() || (el.value && el.type !== 'hidden' ? el.value : '');
  if (!document.documentElement.lang) out.push('3.1.1 <html> sem lang');
  if (!document.querySelector('main')) out.push('1.3.1 página sem <main>');
  document.querySelectorAll('img').forEach(i => { if (!i.hasAttribute('alt')) out.push('1.1.1 imagem sem alt: ' + (i.getAttribute('src') || '').slice(-60)); });
  document.querySelectorAll('input, select, textarea').forEach(f => {
    if (['hidden', 'submit', 'button', 'reset', 'image'].includes(f.type) || !vis(f)) return;
    const lab = (f.id && document.querySelector('label[for="' + CSS.escape(f.id) + '"]')) || f.closest('label');
    if (!lab && !f.getAttribute('aria-label') && !f.getAttribute('aria-labelledby') && !f.getAttribute('title')) out.push('1.3.1 campo sem rótulo: ' + who(f));
  });
  document.querySelectorAll('a[href], button, [role="button"], [role="tab"], summary').forEach(b => { if (vis(b) && !name(b)) out.push('4.1.2 ' + b.tagName.toLowerCase() + ' sem nome: ' + who(b)); });
  document.querySelectorAll('iframe').forEach(f => { if (!f.title) out.push('4.1.2 iframe sem title: ' + who(f)); });
  const ids = {}; document.querySelectorAll('[id]').forEach(e => { ids[e.id] = (ids[e.id] || 0) + 1; });
  Object.keys(ids).filter(k => ids[k] > 1).forEach(k => out.push('4.1.1 id repetido: #' + k + ' (' + ids[k] + 'x)'));
  const hs = [...document.querySelectorAll('h1,h2,h3,h4,h5,h6')].filter(vis);
  const h1 = hs.filter(h => h.tagName === 'H1').length;
  if (h1 !== 1) out.push('1.3.1 ' + h1 + ' títulos h1 visíveis (esperado 1)');
  let last = 0; hs.forEach(h => { const n = +h.tagName[1]; if (last && n > last + 1) out.push('1.3.1 título pula de h' + last + ' para h' + n + ': "' + h.textContent.trim().slice(0, 40) + '"'); last = n; });
  // Contraste
  const parse = c => { let m = /rgba?\\(([\\d.]+),\\s*([\\d.]+),\\s*([\\d.]+)(?:,\\s*([\\d.]+))?/.exec(c); if (m) return [+m[1], +m[2], +m[3], m[4] === undefined ? 1 : +m[4]];
      m = /color\\(srgb ([\\d.e-]+) ([\\d.e-]+) ([\\d.e-]+)(?: \\/ ([\\d.]+))?/.exec(c); if (m) return [m[1] * 255, m[2] * 255, m[3] * 255, m[4] === undefined ? 1 : +m[4]]; return null; };
  const lum = c => { const f = v => { v /= 255; return v <= .03928 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4); }; return .2126 * f(c[0]) + .7152 * f(c[1]) + .0722 * f(c[2]); };
  const mix = (top, bot) => [0, 1, 2].map(i => top[i] * top[3] + bot[i] * (1 - top[3])).concat(1);
  const bgOf = el => { const layers = []; for (let e = el; e; e = e.parentElement) { const s = getComputedStyle(e);
      if (s.backgroundImage !== 'none' && !/gradient/.test(s.backgroundImage)) return null;   // texto sobre foto: não dá para medir
      if (/gradient/.test(s.backgroundImage)) return null;
      const c = parse(s.backgroundColor); if (c && c[3] > 0) { layers.push(c); if (c[3] >= 1) break; } }
    let bg = [255, 255, 255, 1]; for (let i = layers.length - 1; i >= 0; i--) bg = mix(layers[i], bg); return bg; };
  const seen = new Set();
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, { acceptNode: n => n.textContent.trim().length > 1 ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT });
  for (let n; (n = walker.nextNode());) {
    const el = n.parentElement; if (!el || seen.has(el) || !vis(el) || el.closest('svg,option,.visually-hidden,[data-skip-contrast]')) continue; seen.add(el);
    const s = getComputedStyle(el); if (+s.opacity === 0) continue;
    const fg = parse(s.color), bg = bgOf(el); if (!fg || !bg) continue;
    const f = mix(fg, bg), L1 = lum(f), L2 = lum(bg), ratio = (Math.max(L1, L2) + .05) / (Math.min(L1, L2) + .05);
    const size = parseFloat(s.fontSize), large = size >= 24 || (size >= 18.66 && +s.fontWeight >= 700);
    if (ratio < (large ? 3 : 4.5)) out.push('1.4.3 contraste ' + ratio.toFixed(2) + ':1 em ' + who(el) + ' "' + n.textContent.trim().slice(0, 30) + '"');
  }
  return out;
})()`;

const { server, base } = await startServer();
const { chrome, port } = await startChrome();
let total = 0;
for (const page of pages) {
    const found = new Map();
    for (const [theme, attrs] of Object.entries(THEMES)) {
        const { send, close } = await openTab(port);
        await send('Runtime.enable'); await send('Page.enable');
        await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false });
        await send('Page.navigate', { url: base + page }); await sleep(4500);
        await send('Runtime.evaluate', { expression: `document.querySelectorAll('.cookie-banner,#cookie-banner,.jb-cookie').forEach(e => e.remove()); document.documentElement.style.setProperty('--jb-motion-fast', '0s');` +
            Object.entries(attrs).map(([k, v]) => `document.documentElement.setAttribute('${k}', '${v}');`).join('') });
        await sleep(600);
        const r = await send('Runtime.evaluate', { expression: AUDIT, returnByValue: true });
        for (const p of (r.result && r.result.value) || ['erro ao auditar: ' + JSON.stringify(r).slice(0, 200)]) {
            if (!found.has(p)) found.set(p, []);
            found.get(p).push(theme);
        }
        await close();
    }
    total += found.size;
    console.log((found.size ? '✖ ' : '✔ ') + page + (found.size ? '\n    ' + [...found].map(([p, t]) => p + (t.length < 3 ? ' [' + t.join(', ') + ']' : '')).join('\n    ') : ''));
}
chrome.kill(); server.close();
console.log(total ? `\n${total} problema(s)` : '\nNenhum problema encontrado pelas checagens automáticas');
process.exit(total ? 1 : 0);
