---
tags: [banco, supabase, sql]
---

# Funções e triggers

Fonte: `supabase/01_schema.sql`. Quando uma função aparece mais de uma vez no arquivo, vale a **última** definição (ex.: `is_staff`, `set_member_role`, `set_lockdown`, `news_track_changes`, `audit_news`, `staff_profiles`, `list_members`, `security_overview` foram redefinidas pelo bloco da migração 11).

## Helpers de cargo (SECURITY DEFINER, `search_path=public`)
- `my_role()`: devolve `profiles.role` **só se** `age_verified_at` não é nulo **e** (JWT `aal`=`aal2` **ou** (`role='leitor'` e sem fator MFA verificado)). Senão `null`. Desde a migração 12 também exige sessão viva, conta sem banimento e rede não bloqueada (ver o fim desta nota).
- `account_ok()`, `is_staff()` (admin, coordenador, jornalista, **professor**), `is_editor()` (admin, coordenador), `is_admin()`.
- `min_age()` = 16. `site_locked()`, `site_status()` (jsonb, público).

## RPCs chamadas pelo site
| Função | Quem | Efeito |
|---|---|---|
| `hit_news(uuid)` | anon+auth | conta leitura de matéria publicada e não agendada; para em lockdown |
| `hit_site(bool)` | anon+auth | visita do dia (fuso America/Sao_Paulo); não conta em lockdown |
| `delete_my_account()` | auth | exige aal2 se tem MFA; audita e apaga `auth.users` |
| `public_profile(uuid)`, `staff_profiles()` | anon+auth | campos públicos; em lockdown só a equipe |
| `list_members(text)` | editor | inclui e-mail; máx. 200; busca escapada |
| `set_member_role(uuid, text)` | editor | regras da hierarquia ([[Papeis-e-Permissoes]]); registra `role_changes`; avisa admins se mexe em coordenação |
| `set_member_badges(uuid, text[])` | editor | valida contra catálogo `badges`; coordenador só em leitor/jornalista |
| `set_lockdown(bool, text)` | editor | liga/desliga, audita, notifica admins |
| `confirm_age(date)` | auth | confirma idade (menor de 16 → conta apagada) |
| `log_account_event(text)` | auth | registra evento de conta |
| `security_overview()` | editor | resumo p/ aba Segurança (inclui `push_devices`, `push_ready`) |
| `push_subscribe/unsubscribe` | auth | gerencia aparelhos (conta liberada; ≤10) |
| `push_gone(secret, endpoints[])` | anon+auth (**exige** segredo do Vault) | remove aparelhos mortos |

## Triggers
| Trigger | Tabela | Faz |
|---|---|---|
| `check_signup_age` (before insert `auth.users`) | auth.users | bloqueia em lockdown; valida data de nascimento (≥16), descarta-a, marca `jb_age_ok` |
| `on_auth_user_created` | auth.users | cria `profiles` (role sempre `leitor`) |
| `profiles_protect_role` (SECURITY INVOKER) | profiles | reverte mudança de `role` se `current_user` é `anon`/`authenticated` |
| `news_track_changes` | news | snapshot em `news_versions` (20 últimas) e `updated_at`; só campos "versionados" |
| `news_clear_updated` | news (insert) | zera `updated_at` |
| `news_set_creator` / `news_set_editors` | news | criador = `auth.uid()` imutável; só criador/editor altera `editors` |
| `news_clean_labels` | news | descarta tags/selos inexistentes ou inativos |
| `news_guard_featured` (migração 15, ✅ aplicada em 05/12/2026) | news | antes de insert/update: se `current_user` é anon/authenticated e não `is_editor()`, `featured` volta ao valor anterior (ou false) |
| `news_notify` (after update) | news | notifica quem segue / cobertura ao vivo → `notify_users` |
| `comments_set_author` / `comments_protect_update` | comments | força autoria/nome; update só altera `text`, `edited_at` pelo banco |
| `throttle_*` (`throttle_inserts`) | comments, reports, newsletter | 5 comentários/min por conta; visitantes 150/10 min; 150 denúncias e 150 inscrições/10 min (globais) |
| `follows_limit` | follows | ≤500 |
| `audit_*` | news, comments(delete), reports(delete), authors, profiles(role/badges), tags, badges | gravam em `audit_log` |
| `tags_cleanup`, `badges_cleanup` | tags, badges | removem o slug de `news`/`profiles` |

## Notificação / push
`notify_users` agrupa por matéria+tipo não lido em 15 min, mantém 100 por conta e chama `push_dispatch` (pg_net → `/api/push`, lotes de 40; lê `jb_push_hook_url` e `jb_push_hook_secret` do **Vault**; sem eles não faz nada). Ver [[Notificacoes-e-Push]].

## Migração 12 (04/12/2026)
- `my_role()` **redefinida**: além de idade + MFA, exige `session_alive()` (o `session_id` do JWT existe em `auth.sessions`), nenhum banimento ativo em `account_bans` e, para não-admins, `not session_network_blocked()`. `session_trusted()` = sessão viva e aal2 ou sem MFA.
- Sessões: `my_sessions()`, `end_session(id)`, `end_other_sessions()`; `mask_ip(inet)` ([[Sessoes-e-Dispositivos]]).
- Recuperação do MFA: `email_proof_recent()` (amr otp/magiclink ≤15 min), `mfa_recovery_status/request/cancel/complete()`; `log_account_event` redefinida (aal2 + `mfa.verified` cancela pedido pendente) ([[Recuperacao-MFA-por-Email]]).
- Moderação: `admin_users(q, filtro, limit, offset)`, `admin_user_detail(id)`, `can_moderate(id)`, `ban_account`, `unban_account`, `block_network`, `unblock_network` ([[Moderacao-de-Contas]]).
- CAPTCHA: `captcha_required()`, `captcha_grant(segredo, ação)`, gatilho `captcha_consume` (BEFORE INSERT `captcha_comments` em comments e `captcha_reports` em reports) ([[CAPTCHA-Comentarios-e-Denuncias]]).
- Aparência: `site_status()` ampliada (educa/decoration/banner, só no período), `site_appearance()`, `set_site_appearance(...)` ([[Aparencia-do-Site]]). Migração 14 (🔲): + `banner_style` nas duas leituras e `set_site_appearance(p_educa, p_decoration, p_banner, p_starts, p_ends, p_banner_style)` (valida a paleta; a de 5 parâmetros é removida).
- RSS: `rss_sources_admin()`, `rss_add_source`, `rss_review` (admin), `rss_toggle`, `rss_remove`, `rss_store` ([[Integracoes-RSS]]).
- `security_overview()` ganhou `push_hook_ok`, `captcha_server`, `bans_active`, `ip_blocks_active`, `mfa_recoveries_pending`.
- Todas `security definer` com `search_path` fixo; `execute` revogado de `public`/`anon` e dado só a `authenticated` (o próprio corpo confere o cargo).
