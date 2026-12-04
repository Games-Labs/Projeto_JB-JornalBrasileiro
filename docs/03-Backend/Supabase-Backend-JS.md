---
tags: [backend, supabase, frontend]
---

# `supabase-backend.js`

Arquivo: `assets/js/supabase-backend.js` (1062 l.). Só assume quando `JB.remote`. Sobrescreve com `Object.assign` os objetos de [[Camada-de-Dados-JB]]: `News`, `Authors`, `Versions`, `Media`, `Views`, `Comments`, `Reports`, `Newsletter`, `Members`, `Favs`, `Auth`, `Tags`, `Badges`, `Follows`, `Notifications`, `Push`, `Visits`, `Site`.

## Inicialização ✅
- Cliente: `window.supabase.createClient(URL, ANON_KEY)` com `fetchWithTimeout` (15 s; uploads 60 s).
- Carga em paralelo: `session` → `authReady` (perfil + aal), `siteReady` (RPC `site_status`), `dataReady` (news, authors, views, favoritos, tags, badges…), `followsReady`. `JB.ready` e `JB.authReady` expõem isso. Falha → `JB.loadError`.
- Apaga do navegador chaves legadas do modo local (`news, users, session, reports, views, comments, newsletter, authors, versions, seed, roleLog`).
- `compat()` e detecção de RPC ausente: ver [[Camada-de-Dados-JB]].

## Escritas
`run(makeOp, what, undo)`: otimista; `pending` alimenta `JB.flush()`; recusa → rollback + toast + `jb:sync-error`. `Auth.update` trata atualização de 0 linhas como recusa. `Auth.refresh()` relê o perfil.

## Autenticação (resumo; fluxo em [[Autenticacao-e-MFA]])
Métodos assíncronos: login/cadastro, `loginWithGoogle`, `requestPasswordReset`, `verifyRecoveryCode`, `recoveryState`, `updatePassword(next, mfaCode)`, `changePassword(cur, next, captcha, mfaCode)`, `deleteAccount`, `confirmAge`, `mfaFactors/mfaEnroll/mfaVerify/mfaRemove`, `logEvent`, `googleAvailable`, `oauthError`, `finishLogin`, `notifyLive/setNotifyLive`. Turnstile carregado sob demanda (`loadTurnstile`).

## Mídia e anexos
- `Media.upload` → bucket público `news-images`; imagens substituídas/removidas são apagadas (`removeImage`). Ver [[Storage-Buckets]].
- `Reports.upload/newFolder/fileUrls/removeFiles` → bucket privado `report-files` (URLs temporárias). Ver [[Denuncias]].

## Pontos de atenção
- Mensagens de erro padronizadas (`authError`, `mfaError`, `roleError`, `labelError`); CAPTCHA falho e rate limit têm mensagens próprias.
- O guard de senha errada (`jb_login_guard`) vive em `auth.js`, não aqui, e é só cliente (UX).

## Atualização 04/12/2026 (migração 12)
- `siteReady` mapeia também `educa`, `decoration`, `banner` de `site_status`.
- `JB.Sessions {list, end, endOthers}`; `Auth.sendEmailCode/verifyEmailCode` e `Auth.mfaRecoveryStatus/Request/Cancel/Complete` (depois de concluir: `refreshSession` + `refreshAal`).
- `JB.Moderation {users, detail, ban, unban, blockNetwork, unblock, blocks}`; `JB.Site.appearance()/setAppearance()`; `JB.RSS {items, sources, add, review, toggle, remove, sync}` (`sync` → `POST api/rss` com o JWT; 404/405 = sem Function).
- `JB.Captcha.pass(action, widget)` → `POST api/verify`; sem `TURNSTILE_SITE_KEY`, ou Function ausente (404/405/501), segue (`skipped`) e o banco decide. `run()` traduz recusa "captcha" do banco.
- `Notifications.page(offset, limit)` (`range` + `count: 'exact'`); `markRead()` sem ids vai sempre ao servidor e com ids aceita notificações fora do cache.
- Helpers internos `call(fn, args)` e `rpcError()` traduzem 42501/22023/54000 e "falta a migração 12".
