---
tags: [funcionalidade, notificacoes, cloudflare]
estado: funcionando (push conferido em 06/12/2026)
atualizado: 2026-12-05
---

# Notificações e Web Push

**Faz**: leitor **segue** uma matéria (`Follows`) e recebe aviso quando é atualizada/corrigida; pode pedir aviso de toda cobertura ao vivo (`profiles.notify_live`); admins recebem alertas de segurança (lockdown, mudança na coordenação). Aparecem no **sino** (`layout.js::initNotifs`, poll de 60 s, só com aba visível) e na Central; com push ativado, também com o site fechado. ✅ sino / ✅ push (entrega com o site fechado confirmada em 06/12/2026).

**Cadeia**: trigger `news_notify` → `notify_users` (agrupa 15 min, máx. 100/conta) → insert em `notifications` + `push_dispatch` (pg_net, lotes de 40, segredos do **Vault** `jb_push_hook_url`/`jb_push_hook_secret`) → `functions/api/push.js` (valida `X-JB-Hook`, cifra RFC 8291, VAPID) → serviço push do navegador → `sw.js` (`push`, `notificationclick`; URL só `pages/*.html`). Aparelhos mortos (404/410) removidos por `push_gone`.
**Cliente**: `JB.Push` (`supabase-backend.js`, inscrição com `VAPID_PUBLIC_KEY` de `config.js`, espera `serviceWorker.ready` até 8 s), `JB.Notifications`, `JB.Follows`.
**Tabelas**: `follows` (≤500), `notifications`, `push_subscriptions` (≤10/conta).
**Verificado (04/12/2026)**: `pg_net` instalado, 2 segredos no Vault, 2 aparelhos inscritos, 3 notificações. **Cloudflare ✅ desde 06/12/2026** (ver Diagnóstico abaixo). Configuração necessária: `VAPID_PRIVATE_KEY`, `PUSH_HOOK_SECRET` no Cloudflare e os dois segredos no Vault ([[Segredos-e-Variaveis]]). Aba Segurança mostra "Notificações push" verde quando pronto (`security_overview.push_ready`).
**iOS**: push só com o app instalado (iOS 16.4+).
**Riscos**: sem `pg_net`/Vault o banco ignora o push silenciosamente (só sino). Falhas de entrega só aparecem em `raise warning`.

## Atualização 04/12/2026
- **Causa do push não chegar** (achada nos logs do `pg_net`): o segredo `jb_push_hook_url` do Vault ainda tinha o endereço de exemplo ("Could not resolve hostname"). **Corrigido no Vault** (com autorização). Falta no Cloudflare: `VAPID_PRIVATE_KEY` e `PUSH_HOOK_SECRET` (a Function responde 503 sem eles). Diagnóstico novo: `GET /api/push`, `security_overview.push_hook_ok`, contagem de falhas por motivo no log da Function.
- **Sino/logout**: `layout.js` usava `Notifications` sem importar de `JB` (`ReferenceError: Notifications is not defined`, item 11.4 do plano), o que interrompia o `authReady.then` antes de ligar o botão "Sair". Corrigido; o sino fica isolado em `try` para não derrubar o resto ([[Layout-Cabecalho-Rodape]]).
- **Central**: notificações **paginadas no servidor** (20 por página) e "Marcar todas como lidas" alcança também as que estão fora do cache do sino ([[Paginacao]]).
- Banir uma conta (`ban_account`) apaga as inscrições de push dela. Desconectar um aparelho em "Dispositivos conectados" **não** apaga a inscrição de push daquele navegador (ela é por navegador, não por sessão).

## Diagnóstico 05-06/12/2026
- O banco chamava `/api/push`, mas a Function respondia **401 `não autorizado`** (última vez em 05/12, 22:59 UTC, em `net._http_response`): o `PUSH_HOOK_SECRET` do deploy publicado era diferente de `jb_push_hook_secret` do Vault. Depois de um novo deploy (06/12, ~02:00 UTC), um teste com o segredo do Vault e nenhum aparelho respondeu **200**, e um push de teste para os 2 aparelhos inscritos (FCM, contas da equipe) teve `sent: 2`, sem falhas, e **chegou** com o site fechado (confirmado pelo usuário).
- Variável trocada no Cloudflare só vale num **deploy novo**; o endereço `xxxx.jornalbrasileiro.pages.dev` é um deploy fixo e guarda os valores antigos.
- Como conferir: `select status_code, content from net._http_response order by created desc limit 5;` (o `pg_net` guarda poucas horas). 401 = segredo diferente; 503 = faltam variáveis; `failed` com `HTTP 403` = chave VAPID diferente da usada na inscrição.
- O push **não** avisa sobre toda matéria nova: só atualização/correção de matéria **seguida**, atualização de cobertura ao vivo (seguidores ou `notify_live`) e alertas de segurança. Hoje: 2 matérias seguidas, 0 contas com `notify_live`.
