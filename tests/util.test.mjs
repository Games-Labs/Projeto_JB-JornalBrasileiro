// Utilitários de assets/js/storage.js: escape de HTML, links, texto rico, fórmulas, vídeo, senha, paginação.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadJB } from './helpers/load-storage.mjs';

const JB = loadJB();
const u = JB.util;

test('esc escapa os 5 caracteres especiais', () => {
    assert.equal(u.esc(`<a href="x" onclick='y'>&</a>`), '&lt;a href=&quot;x&quot; onclick=&#39;y&#39;&gt;&amp;&lt;/a&gt;');
});

test('safeUrl só aceita http e https', () => {
    assert.equal(u.safeUrl('https://exemplo.com/a'), 'https://exemplo.com/a');
    assert.equal(u.safeUrl('javascript:alert(1)'), '');
    assert.equal(u.safeUrl(' data:text/html,<b>'), '');
    assert.equal(u.safeUrl('//exemplo.com'), '');
});

test('inlineHTML: negrito, itálico e link, sem deixar HTML passar', () => {
    const h = u.inlineHTML('**forte** e *leve* [site](https://exemplo.com) <script>alert(1)</script>');
    assert.match(h, /<strong>forte<\/strong>/);
    assert.match(h, /<em>leve<\/em>/);
    assert.match(h, /<a href="https:\/\/exemplo.com" target="_blank" rel="noopener noreferrer nofollow">site<\/a>/);
    assert.ok(!h.includes('<script>'));
    assert.match(h, /&lt;script&gt;/);
});

test('inlineHTML recusa links javascript: e atributos injetados', () => {
    const h = u.inlineHTML('[clique](javascript:alert(1)) [x](https://a.com" onmouseover="alert(1))');
    assert.ok(!/href="javascript/i.test(h));
    assert.ok(!/onmouseover="/.test(h.replace(/&quot;/g, '')) || !/<a [^>]*onmouseover/.test(h));
});

test('bodyHTML monta intertítulo, citação, lista e escapa tudo', () => {
    const h = u.bodyHTML(['## Título <i>', '> citação', '- um', '- dois', 'texto & mais']);
    assert.match(h, /<h2[^>]*>Título &lt;i&gt;<\/h2>/);
    assert.match(h, /<blockquote/);
    assert.match(h, /<ul><li>um<\/li><li>dois<\/li><\/ul>/);
    assert.match(h, /texto &amp; mais/);
});

test('bodyHTML: imagem só de https, da galeria ou data URL de imagem', () => {
    assert.match(u.bodyHTML(['![legenda](https://exemplo.com/f.webp)']), /<figure class="body-figure"/);
    assert.doesNotMatch(u.bodyHTML(['![x](javascript:alert(1))']), /<figure/);
    assert.doesNotMatch(u.bodyHTML(['![x](http://exemplo.com/f.jpg)']), /<figure/);
    assert.match(u.bodyHTML(['![a "b"](https://exemplo.com/f.webp)']), /alt="a &quot;b&quot;"/);
});

test('texToMathML gera MathML para fração e raiz, e escapa texto', () => {
    const m = u.texToMathML(String.raw`\frac{a}{b} + \sqrt{x}`, false);
    assert.match(m, /<math/);
    assert.match(m, /<mfrac>/);
    assert.match(m, /<msqrt>/);
    assert.doesNotMatch(u.texToMathML('<script>', false), /<script>/);
});

test('parseVideo aceita só identificadores do YouTube', () => {
    assert.equal(u.parseVideo('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    assert.equal(u.parseVideo('https://youtu.be/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    assert.equal(u.parseVideo('https://exemplo.com/watch?v=dQw4w9WgXcQ'), '');
    assert.equal(u.parseVideo('javascript:alert(1)'), '');
});

test('passwordIssues exige 8+, minúscula, maiúscula, número e símbolo', () => {
    assert.ok(u.passwordIssues('abc').length >= 4);
    assert.equal(u.passwordIssues('Abcdef1!').length, 0);
});

test('paginate corta a lista e corrige páginas fora do intervalo', () => {
    const list = Array.from({ length: 25 }, (_, i) => i);   // arrays de outro contexto (vm): compara pelo JSON
    assert.deepEqual(JSON.parse(JSON.stringify(u.paginate(list, 2, 10))), { items: [10, 11, 12, 13, 14, 15, 16, 17, 18, 19], page: 2, pages: 3, total: 25 });
    assert.equal(u.paginate(list, 99, 10).page, 3);
    assert.equal(u.paginate([], 1, 10).pages, 1);
});
