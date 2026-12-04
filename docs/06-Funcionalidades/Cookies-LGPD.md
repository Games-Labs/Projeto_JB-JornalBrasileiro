---
tags: [funcionalidade, privacidade]
estado: implementado
---

# Cookies e armazenamento (LGPD)

`JB.Cookies` (`storage.js`): consentimento v2 em `jb_cookies`; categorias `necessary` (sempre), `preferences`, `statistics`, `location`, `external`. `Cookies.allows(k)`; evento `jb:consent`; retirar consentimento apaga o que dependia dele (`jb_history`, `jb_place` sem `preferences`; `jb_visit_day` sem `statistics`). UI em `layout.js` (`cookieUI`, `paintCookieTable`, `initCookies`) e `institucional.html#cookies`. Sem escolha, só o necessário.
| Categoria | Controla |
|---|---|
| preferences | `jb_history`, `jb_place` |
| statistics | `jb_visit_day` (contagem de visitantes diferentes) |
| location | `/api/local` (cidade pela conexão) |
| external | imagens de terceiros (miniatura do YouTube, escudos de clubes) |
Chaves sempre usadas: `jb_theme`, `jb_a11y`, `jb_cookies`, `jb_favs`, `jb_drafts` (equipe), `jb_ext`.
❓ Parecer jurídico LGPD não está no repositório; o texto de política vive em `pages/institucional.html`.
