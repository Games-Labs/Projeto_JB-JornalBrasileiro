---
tags: [seguranca, csp, cloudflare]
---

# CSP e cabeçalhos (`_headers`)

Aplicado pelo Cloudflare Pages a `/*`:
- **CSP**: `default-src 'self'`; `script-src 'self' 'sha256-…' https://challenges.cloudflare.com` (o hash cobre **apenas** o script inline de tema); `frame-src` Turnstile e `youtube-nocookie.com`; `style-src 'self' 'unsafe-inline'`; `font-src 'self'`; `img-src 'self' data: blob: https:`; `connect-src 'self'` + host Supabase (https e wss); `manifest-src 'self'`; `object-src 'none'`; `base-uri 'self'`; `form-action 'self'`; `frame-ancestors 'self'`; `upgrade-insecure-requests`.
- `Strict-Transport-Security: max-age=31536000` (sem `includeSubDomains`/preload), `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`, `X-Frame-Options: SAMEORIGIN`, `Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()`, `Cross-Origin-Opener-Policy: same-origin`.
- Cache: `/assets/js/*` e `/assets/css/*` e `/sw.js` `no-cache`; img/fonts/favicon/vendor `public, max-age=3600`; manifest com `Content-Type: application/manifest+json`; `/pages/redefinir-senha*` `Referrer-Policy: no-referrer` + `Cache-Control: no-store`.

## Regras de manutenção
- Sem JS/handlers inline (exceto o script de tema). Mudou **um caractere** do script de tema em qualquer página → recalcular o sha256 e atualizar `script-src` (comando em `docs/DEPLOY.md`), senão o tema escuro falha.
- Trocou o projeto Supabase → atualizar `connect-src` (e `config.js`, `functions/_lib/seo.js`, `functions/api/push.js`).
- Nunca `max-age` em `/assets/js|css/*` (o SW pegaria o JS velho do cache HTTP com HTML novo).

## Pontos fracos conhecidos
- `style-src 'unsafe-inline'` (necessário para estilos dinâmicos) e `img-src https:` amplo (escudos/fotos de terceiros).
- O host do Supabase fica exposto no repositório (público por design).
- ❓ Se o arquivo `_headers` realmente chega a todas as respostas das Functions de SEO: o README diz que sim, testado só em simulador.

## Erros de console investigados (04/12/2026)
- **Cloudflare Insights**: o Cloudflare injeta `static.cloudflareinsights.com/beacon.min.js` quando o Web Analytics está ligado; a CSP bloqueia (correto). Decisão: **desligar o Web Analytics** no painel (a CSP não foi afrouxada). Ver `docs/DEPLOY.md`.
- **Fontes / `content.js`**: vinham de uma extensão de antivírus instalada no computador de teste, que injeta scripts e estilos na página; não ocorrem num perfil limpo do Chrome. Nada a mudar no site.
- **"Notifications is not defined"**: era bug do `layout.js` (corrigido; ver [[Layout-Cabecalho-Rodape]]).
- Nenhum hash/CSP mudou nesta rodada: as páginas novas (`admin-usuarios`, `admin-aparencia`, `admin-rss`) copiam o script de tema byte a byte (conferido) e não têm JS inline; o Turnstile já estava liberado em `script-src`/`frame-src`; `/api/verify` e `/api/rss` são do próprio site (`connect-src 'self'`).
