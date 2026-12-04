---
tags: [funcionalidade, frontend]
estado: implementado
---

# Busca e listagens

`news-list.js` (configurado por `data-category|kind|hero|filter`): `?q=` usa `News.search` (texto simples via `util.plainText`); filtros por editoria `?cat=`, tipo e veredito (`b.dataset.f`, `data-filter`); "hero" com destaque. Busca avançada (palavras, autor, editoria, tipo, período) em `noticias.html`: caixa `#adv-box` (`<details open>`, **aberta por padrão** desde 04/12/2026), formulário GET `#adv-form` preenchido pelos parâmetros da URL em `news-list.js` ✅. Só existe em `noticias.html` (as páginas de editoria, como `politica.html`, não têm a caixa). `arquivo.js` agrupa por mês; `tag.js`/`autor.js` listam por tag/autor (inclui coautoria). Todas as publicadas continuam em memória, mas as listas são **paginadas na tela** desde 04/12/2026 (18 por página, `?p=` na URL; arquivo 60) — ver [[Paginacao]].
