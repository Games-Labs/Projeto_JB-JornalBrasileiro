---
tags: [arquitetura, dados, frontend]
---

# Camada de dados `JB.*`

Arquivos: `assets/js/storage.js` (1537 linhas, define `window.JB`) e `assets/js/supabase-backend.js` (1062 linhas, sobrescreve in place quando `JB.remote`). Ver [[Modos-de-Execucao]].

## Objetos exportados (`window.JB`, final de `storage.js`)
- **Estado/sincronia**: `remote`, `mode`, `ready`, `authReady`, `loadError`, `flush()`, `storageOk()`.
- **Constantes**: `CATEGORIES`, `KINDS`, `SUBJECTS`, `EDUCA_KINDS`, `ALL_CATEGORIES`, `ALL_KINDS`, `DIVISIONS`, `VERDICTS`, `OPINION_KINDS`, `VERSIONED`, `IMAGES`, `STATUS`, `STATUS_FLOW`, `ROLES`, `STAFF_ROLES`, `JOURNALIST_STATUSES`, `BADGES`, `BADGE_COLORS`, `CHART_TYPES`, `PASSWORD_MIN`, `MIN_AGE`, `KEYS`.
- **Domínios**: `News`, `Authors`, `Versions`, `Auth`, `Members`, `Reports`, `Cookies`, `Views`, `Favs`, `History`, `Comments`, `Newsletter`, `Theme`, `A11y`, `Media`, `Drafts`, `Site`, `Tags`, `Badges`, `Follows`, `Notifications`, `Push`, `Visits`, `Ext`, `Captcha`, `Security`.
- **`JB.util`**: renderização (`bodyHTML`, `inlineHTML`, `blockOf`, `chartHTML`, `videoHTML`, `texToMathML`, `newsCard`, `avatarHTML`, selos), segurança (`esc`, `safeUrl`, `safeImg`, `imgSrc`), caminhos (`root`, `articleUrl`, `profileUrl`), agendamento (`isPublished`, `isScheduled`), estados (`loadingHTML`, `errorHTML`), senha/idade (`passwordIssues`, `ageFrom`).

## Convenções
- **Sempre** acessar dados por `JB.*`, nunca por chaves de localStorage (`JB.KEYS` é só referência).
- Leituras são síncronas (cache). Carregamento sob demanda (resolve `true` ao terminar, também no modo local): `Comments.load(newsId?)`, `Reports.load()`, `Newsletter.load()`, `Versions.load(newsId)`, `Members.loadStaff()`, `Visits.load()`.
- `News.all()` = só publicadas da divisão **jb**; `News.published()` = todas as divisões; `News.byDivision(d)`; `News.everything()` = tudo (painel). Notícia legada sem `status` conta como publicada. Agendada = `publicada` com `date` futura (`util.isScheduled`).
- `util.withDefaults(n)` para linhas que podem faltar campos novos.
- Esperar `await JB.flush()` (true = tudo salvo) **antes** de dizer ao usuário que algo foi salvo.
- `JB.authReady` para páginas de conta; `JB.ready` para páginas de conteúdo.

## Cache e rollback (modo Supabase) ✅
`supabase-backend.js` mantém `C = { me, news, authors, versions, comments, reports, views, favs, … }`. Escritas passam por `run(makeOp, what, undo)`: otimista, `pending` set (alimenta `flush`), em recusa executa `undo`, mostra toast e dispara `jb:sync-error`. Timeouts: 15 s (uploads 60 s) em `fetchWithTimeout`.

## Compatibilidade com esquema antigo ✅
`compat(key, build)` rebaixa a lista de colunas ao receber erro `42703` (`schema.news` 3→0, `comments`, `authors.official`, `reports.attachments`). RPCs ausentes (`PGRST202`, `42883`, tabela `42P01`/`PGRST205`) caem em fallback (`site_status` = aberto). Isso mantém o site no ar se o deploy preceder uma migração ([[Migrations]]).

> Divergência: o `CLAUDE.md` antigo citava `schema.news 2` como máximo; o código tem `schema = { news: 3, … }` (nível 3 = migração 11). Ver [[Divergencias-Docs-vs-Codigo]].

## APIs novas (04/12/2026)
`JB.Sessions`, `JB.Moderation`, `JB.RSS`, `JB.Captcha.pass`, `JB.Site.appearance/setAppearance`, `JB.Notifications.page`, `JB.DECORATIONS`, `util.paginate`, `util.pagerHTML`, `util.deviceLabel`. No modo local (`storage.js`): aparência funciona (só neste navegador, com agenda), `Moderation.users` lista as contas locais, as demais ações respondem "Disponível só no site publicado (Supabase)". Detalhes: [[Supabase-Backend-JS]], [[Paginacao]].
