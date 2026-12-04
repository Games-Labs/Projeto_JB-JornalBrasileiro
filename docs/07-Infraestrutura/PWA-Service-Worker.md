---
tags: [infraestrutura, pwa]
estado: implementado
---

# PWA e service worker

Arquivos: `sw.js` (raiz, 141 l.), `assets/favicon/site.webmanifest`, `pages/offline.html`, registro em `layout.js` (só `https?:` **e** modo Supabase).

## `sw.js` ✅
- **Rede primeiro** para tudo; cópia só como fallback offline. Caches `jb-pages-v1` (máx. 150) e `jb-data-v1` (máx. 20). `VERSION` só muda para descartar caches antigos.
- Pré-cache: capa, offline, CSS, bundles, JS principais (home, services, news-list, article), fontes principais, favicon.
- Dados: só REST do Supabase em `news`/`authors` **sem token de conta** (`publicData`); nada de perfil/rascunho/painel. URLs com `code|token|…` nunca são guardadas (`SENSITIVE`); respostas `no-store` não são guardadas.
- Scripts/estilos/manifest do próprio site são rebuscados com `cache:'no-cache'` (evita HTML novo + JS velho).
- Navegação sem rede e sem cópia → `pages/offline.html`; matéria nunca aberta usa a mesma página (`ignoreSearch`).
- Ignora `/api/`, `sw.js`, métodos ≠ GET e `Range`.
- Push: `push` e `notificationclick` ([[Notificacoes-e-Push]]).

## Manifest
`name` "Jornal Brasileiro (JB)", `short_name` "JB", `display: standalone`, tema `#941F2B`, fundo `#F5F3EF`, `start_url`/`scope` `../../` (relativos ao manifest), 4 ícones (192/512, normal e maskable) e `shortcuts`.

## App instalado
`layout.js` recarrega páginas de leitura quando o app volta após ≥5 min (não se há texto digitado, nem em painel/editor) e chama `registration.update()`.

## Cuidados
Nunca dar `max-age` a `/assets/js|css/*` em `_headers`. Para desativar o PWA: apagar `sw.js` e o registro no `layout.js`.
