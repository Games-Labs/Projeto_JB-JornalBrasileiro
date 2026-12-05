---
tags: [infraestrutura, cloudflare, deploy]
---

# Cloudflare Pages e deploy

Passo a passo oficial: `docs/DEPLOY.md` (não duplicado aqui).
- Projeto Pages conectado ao Git; branch de produção: na prática **`forkv2online`** (ver abaixo; o `DEPLOY.md` sugere `main` para um projeto novo); framework `None`; sem build; **output `/`** (a raiz inteira do repositório é publicada: `functions/` vira Functions, `_headers` aplica cabeçalhos, `404.html` é a página 404).
- Endereço do site publicado: `jornalbrasileiro.pages.dev` ✅. Em 05/12/2026 os arquivos servidos ali (`assets/js/supabase-backend.js`, `assets/js/layout.js`) eram idênticos aos do commit `5fdc1a8`, que só existe na `forkv2online` (a `main` está 14 commits atrás): o push em `origin/forkv2online` é o que publica. Confirme em **Workers & Pages → projeto → Settings → Builds → Production branch**.
- Branch atual do trabalho: `forkv2online` (a `main` ficou para trás).
- Após o deploy: Redirect URLs/Site URL no Supabase; conferir prévia (WhatsApp/Facebook cacheiam por dias; usar `?v=2`).
- Testar como no Cloudflare: `npx wrangler pages dev .` (README/DEPLOY); `npx serve .` não aplica `_headers` nem Functions.
- Limite gratuito: 100 mil execuções de Functions por dia.

## Efeito colateral importante
Tudo o que está versionado fora do `.gitignore` é público em `https://SITE/…`, inclusive `docs/` e `supabase/*.sql` ([[Vulnerabilidades-e-Riscos]]). Para esconder, seria preciso `_redirects`/`_headers` ou mover os arquivos (não feito).

## Arquivos de configuração do Pages
`_headers` ([[CSP-e-Cabecalhos]]), `functions/` ([[Cloudflare-Functions]]), `404.html`. Não existem `wrangler.toml`, `_redirects` nem pipeline CI.
