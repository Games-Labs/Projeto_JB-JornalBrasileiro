---
tags: [pendencias, auditoria]
---

# Dúvidas e itens não verificados

A auditoria começou **estática** (repositório) e em 04/12/2026 foi complementada por consultas somente-leitura ao Supabase ([[Estado-Real-Supabase]]). O site não foi executado.

## Não verificado (ambiente)
- ✅ ~~Migrações aplicadas e dados~~: verificado ([[Estado-Real-Supabase]]).
- Configuração de Auth do painel Supabase (SMTP, templates, CAPTCHA, Google, rate limits): sem ferramenta de leitura disponível. (Advisors ✅ lidos; MFA ✅: admin e coordenador têm fator verificado.)
- ~~Segredos do **Cloudflare** (`VAPID_PRIVATE_KEY`, `PUSH_HOOK_SECRET`); push de ponta a ponta.~~ ✅ 06/12/2026: segredos iguais ao Vault, push de teste entregue com o site fechado.
- Cotações (05/12/2026): reservas conferidas de dentro do Cloudflare com um worker temporário; falta conferir `/api/ext?src=rates|ptax` no site publicado depois do deploy e se `AWESOMEAPI_KEY` foi cadastrada (sem ela a PTAX fica indisponível: o BC responde 403 ao Cloudflare).
- URL de produção e se `docs/`/`supabase/` estão acessíveis publicamente (o conector Cloudflare lista só Workers; não vê Pages).
- Se os cabeçalhos de `_headers` chegam às respostas das Functions.

## Não verificado (código)
Arquivos lidos só por estrutura/trechos (não linha a linha): `storage.js` (parsers de TeX, charts, modo local), `supabase-backend.js` (Auth/Members/Reports internos), `editor.js`, `admin.js`, `services.js`, `home.js`, `article.js`, `news-list.js` e todos os `.html` (checou-se apenas `<body>`, scripts e `noindex`). `06_exemplos_secoes.sql`, `02_seed.sql` e os arquivos 04, 05, 07, 08, 09, 10, 11 foram vistos pelo cabeçalho; o conteúdo equivalente foi lido em `01_schema.sql`.
Possíveis divergências entre `01_schema.sql` e as migrações separadas **não foram comparadas** linha a linha.

## Perguntas em aberto
1. O README diz que o painel logado com contas reais de coordenador/jornalista "ainda não foi testado": isso mudou? --Foi testado
2. A newsletter envia e-mails em algum lugar? (nada no repositório) --Não...
3. O professor deve ler rascunhos de outras divisões? --Não!
4. `docs/` deve ser público no site? 
5. `CLAUDE.md`/`.gitignore` ignorados são intencionais?
