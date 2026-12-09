// Carrega assets/js/storage.js num contexto isolado (node:vm) com um "navegador" mínimo e devolve o JB.
// Sem dependências: roda com `node --test tests/`.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = fileURLToPath(new URL('../../', import.meta.url));

export function loadJB(config) {
    const mem = new Map();
    const attrs = {};
    const window = {
        JB_CONFIG: config || { SUPABASE_URL: 'COLE_AQUI', SUPABASE_ANON_KEY: 'COLE_AQUI' },
        localStorage: { getItem: k => (mem.has(k) ? mem.get(k) : null), setItem: (k, v) => mem.set(k, String(v)), removeItem: k => mem.delete(k) },
        sessionStorage: { getItem: () => null, setItem() { }, removeItem() { } },
        document: {
            documentElement: { setAttribute: (k, v) => { attrs[k] = v; }, removeAttribute: k => { delete attrs[k]; }, getAttribute: k => attrs[k] ?? null },
            body: { dataset: { root: '' } },
            dispatchEvent() { }, addEventListener() { }
        },
        navigator: { userAgent: 'node-test' },
        location: { href: 'http://localhost/', origin: 'http://localhost', pathname: '/', search: '', hash: '' },
        addEventListener() { },
        CustomEvent: class { constructor(t, o) { this.type = t; this.detail = o && o.detail; } },
        matchMedia: () => ({ matches: false, addEventListener() { } }),
        crypto: globalThis.crypto, URL, URLSearchParams, TextEncoder, console, setTimeout, clearTimeout, Date, Math, JSON, Intl
    };
    window.window = window;
    Object.assign(window, { localStorage: window.localStorage, document: window.document });
    const ctx = vm.createContext(window);
    vm.runInContext(readFileSync(root + 'assets/js/storage.js', 'utf8'), ctx, { filename: 'storage.js' });
    return window.JB;
}
