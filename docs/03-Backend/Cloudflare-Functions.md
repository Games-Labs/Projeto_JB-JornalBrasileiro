---
tags: [backend, cloudflare]
---

# Cloudflare Pages Functions

Pasta `functions/` (publicada junto, sem configuração). Rodam no edge; módulos ES. `functions/_lib/seo.js` **não exporta handler** (não é rota).

| Rota | Arquivo | O que faz | Estado |
|---|---|---|---|
| `/` | `functions/index.js` | `withSiteTags` na capa (OG, canonical, JSON-LD NewsMediaOrganization + WebSite) | ✅ |
| `/pages/*` | `functions/pages/[[path]].js` | `withSiteTags` nas demais páginas, a partir de `<title>` e `<meta description>`; `noindex` → só canonical | ✅ |
| `/pages/noticia?id=` | `functions/pages/noticia.js` | Busca a matéria **publicada** no Supabase (chave pública, timeout 2 s) e reescreve `<head>` (título, descrição, OG/Twitter, canonical, JSON-LD `NewsArticle`/`OpinionNewsArticle`); falha → tags genéricas; `Cache-Control: public, max-age=0, must-revalidate` | ✅ |
| `/sitemap.xml` | `functions/sitemap.xml.js` | Capa + 20 seções + até 5000 matérias; cache 1 h (sem cache se Supabase falhar) | ✅ |
| `/robots.txt` | `functions/robots.txt.js` | `Allow: /`; `Disallow: /supabase/ /functions/ /docs/`; aponta o sitemap | ✅ |
| `/rss.xml` | `functions/rss.xml.js` | RSS 2.0 das 40 publicações mais recentes; cache 15 min | ✅ |
| `/api/ext` | `functions/api/ext.js` | Proxy com allowlist para serviços externos ([[Servicos-Externos]]) | ✅ |
| `/api/local` | `functions/api/local.js` | Cidade aproximada via `request.cf` (sem guardar nada); só chamada com consentimento "location" | ✅ |
| `/api/push` | `functions/api/push.js` | Entrega Web Push: valida `X-JB-Hook` (comparação em tempo constante), criptografa (RFC 8291), assina VAPID (RFC 8292), remove aparelhos 404/410 via RPC `push_gone`. **GET** devolve só `{configured, vapid, hook}` (se os segredos existem) para a aba Segurança; falhas de entrega contadas por motivo em `failed` e no log (`JB push: …`). Segredo diferente do Vault → 401 | ✅ entrega conferida em 06/12/2026 |
| `/api/verify` | `functions/api/verify.js` | CAPTCHA de comentários/denúncias: confere o token Turnstile (`siteverify`, `remoteip`, ação) e chama `captcha_grant` com o JWT da conta. GET → `{configured}`. Sem `TURNSTILE_SECRET`/`CAPTCHA_HOOK_SECRET` → 501 (o navegador segue); `CAPTCHA_HOOK_SECRET` diferente do Vault → 500 `config` e log `JB captcha: …` ([[CAPTCHA-Comentarios-e-Denuncias]]) | ✅ conferido em 06/12/2026 |
| `/api/rss` | `functions/api/rss.js` | Sincroniza uma fonte RSS aprovada: permissão por `rss_sources_admin` (JWT da coordenação), download limitado (https, sem IP interno, ≤3 redirecionamentos, 8 s por etapa **valendo até o fim do corpo** e 15 s no total — desde 05/12/2026; antes o prazo parava nos cabeçalhos e um servidor lento segurava a Function —, 1,5 MB), leitura RSS/Atom sem DOM, grava por `rss_store` ([[Integracoes-RSS]]) | ✅ código / ❓ produção |

## Detalhes
- URL/chave do Supabase: `env.SUPABASE_URL`/`SUPABASE_ANON_KEY` ou valores padrão **públicos** embutidos em `seo.js` e `push.js` (têm que acompanhar `config.js` se o projeto mudar).
- `push.js`: máx. 40 aparelhos por chamada; só endpoints de serviços conhecidos; `url` só `pages/...html` válido.
- `_headers` e `404.html` fazem parte do deploy; Functions de HTML mantêm os cabeçalhos de segurança.
- Variáveis/segredos: [[Segredos-e-Variaveis]]. SEO: [[SEO-e-Previas]]. Push: [[Notificacoes-e-Push]].

## Limitações
- Fora do Cloudflare (file://, servidor estático) nada disso roda; o site funciona sem as Functions (exceto prévias, push e `/api/ext`, que cai em chamada direta).
- Plano gratuito: 100 mil execuções/dia; só páginas HTML passam pelas Functions de SEO.
- `rss.xml` e `sitemap.xml` não aparecem em `_headers` (cache definido pela própria resposta).

## Atualização 04/12/2026
- `ext.js`: nova fonte `?src=ptax` (PTAX do Banco Central, cotação mais recente dos últimos 10 dias em uma consulta, cache 30 min) e **cópia de reserva** por fonte (`STALE_TTL` 2 dias): se a fonte cair, responder fora do formato ou devolver 429 (a AwesomeAPI faz isso com IPs do Cloudflare), entrega a última resposta válida com `X-JB-Stale: 1` e segura novas tentativas por 60 s. Respostas são validadas (`valid()`) antes de virar "cópia boa". Antes disso `/api/ext?src=rates` respondia **502** em produção.
- Testes: `verify.js`/`rss.js` em Node com `fetch` simulado (25/25) e leitura de feeds reais (Agência Brasil, g1, NASA); `ext.js` com PTAX real e 429 simulado (6/6). Nenhuma das três rodou ainda no Cloudflare publicado ([[Situacao-dos-Testes]]).
- `verify.js` e `rss.js` também têm a URL/chave **pública** do Supabase embutidas como padrão (trocar junto com `config.js`).
