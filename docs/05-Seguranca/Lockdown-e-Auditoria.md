---
tags: [seguranca, lockdown, auditoria]
---

# Modo lockdown e auditoria

> ⚠️ Em 04/12/2026 o lockdown está **ligado** no banco real (desde 02/12). Ver [[Estado-Real-Supabase]].

## Lockdown ✅
- Estado em `site_settings` (linha única `id=1`): `lockdown`, `lockdown_message` (≤500), `changed_at`, `changed_by_name`. **Sem grants** na tabela; leitura por `site_status()` (público), escrita por `set_lockdown(bool, text)` (editor; audita `site.lockdown_on/off` e notifica admins com `notify_admins`).
- Efeitos **no banco**: políticas restritivas `lockdown: *` (news select, comments, reports, newsletter, favorites, authors, news_views, profiles update, follows) deixam só a equipe (conta liberada) ler/gravar; `check_signup_age` recusa cadastros; `hit_news` e `hit_site` param; `public_profile`/`staff_profiles` só para equipe; `report_upload_ok` exige equipe; `news_notify` não dispara.
- Efeito **na interface** (`layout.js::lockdown`): equipe vê faixa de aviso com botão "Gerenciar" (editor); os demais veem tela de bloqueio com login da equipe. É só apresentação — a proteção é o RLS.
- **Migração 16 (✅ aplicada em 05/12/2026)**: as restritivas passam a usar `is_newsroom()`: só a **redação** (admin, coordenador, jornalista) passa pelo lockdown; o professor continua vendo e editando os materiais do Educa (autores, perfis da equipe e tags seguem liberados para ele) e o aviso dele diz que o restante do jornal fica fechado.
- **Auditoria nova (migração 17)**: `account.mfa.codes_generated`, `account.mfa.code_failed`, `account.mfa.recovered_code`, `account.mfa.recovery_password_failed`, `account.mfa.recovery_approved`, `account.mfa.recovery_rejected` ([[Recuperacao-MFA-por-Email]]).
- Painel: aba Segurança (`admin-seguranca.html`, `initSecurity`), `JB.Site.status()/setLockdown()`.
- Lacunas: ❓ não há teste no repositório; imagens já no bucket público `news-images` continuam acessíveis por URL direta durante o lockdown (Storage não é afetado pelas políticas acima).

## Auditoria ✅
`audit_log` (só leitura para editores; escrita por triggers/`audit()`/`log_account_event`). Eventos: `news.create/edit/status/delete/featured/editors`, exclusão de comentário e de denúncia, autores, mudança de cargo e de selos, `tag.*`/`badge.*`, `site.lockdown_*`, `account.*` (login, MFA, senha, idade confirmada, menor de idade apagado, conta excluída). Guarda ator, cargo, alvo e `details` (≤4 KB). Autor "Sistema / SQL Editor" quando não há `auth.uid()`.
- UI: aba "Segurança" lista a auditoria e `security_overview()` mostra contas, idade pendente, MFA da equipe, últimas 24 h, estado do push.
- Não há política de retenção/limpeza do `audit_log` (🟡 crescimento ilimitado).

## Ações novas na auditoria (migração 12)
`account.ban`, `account.unban`, `account.session_ended`, `account.sessions_ended`, `account.mfa.recovery_requested`, `account.mfa.recovery_cancelled`, `account.mfa.recovered`, `site.ip_block`, `site.ip_unblock` (IP mascarado), `site.appearance`, `rss.create`, `rss.approve`, `rss.revoke`, `rss.on`, `rss.off`, `rss.delete`. O filtro da aba Segurança ganhou "Site (lockdown, aparência, redes)" e "Integrações RSS"; o rótulo de cada ação fica em `ACTIONS` (`admin.js`, compartilhado com o histórico das contas).
A aba Segurança também mostra "CAPTCHA em comentários e denúncias" (`captcha_server` + `GET /api/verify`) e "Moderação de contas" (banidas, redes bloqueadas, recuperações pendentes).
