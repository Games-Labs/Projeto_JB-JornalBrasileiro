---
tags: [funcionalidade, frontend]
estado: implementado
---

# Busca e listagens

`news-list.js` (configurado por `data-category|kind|hero|filter`): `?q=` usa `News.search` (texto simples via `util.plainText`); filtros por editoria `?cat=`, tipo e veredito (`b.dataset.f`, `data-filter`); "hero" com destaque. Busca avançada (autor, tipo, período, editoria) em `noticias.html` (conforme README; lógica em `news-list.js`, não lida linha a linha ❓). `arquivo.js` agrupa por mês; `tag.js`/`autor.js` listam por tag/autor (inclui coautoria). Todas as publicadas continuam em memória, mas as listas são **paginadas na tela** desde 04/12/2026 (18 por página, `?p=` na URL; arquivo 60) — ver [[Paginacao]].
