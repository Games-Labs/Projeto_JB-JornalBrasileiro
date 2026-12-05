---
tags: [banco, supabase, sql]
---

# Tabelas (schema `public`)

Fonte: `supabase/01_schema.sql` (espelha as migrações 04–11). Todas com RLS habilitado ([[Politicas-RLS-e-Privilegios]]). Estado: ✅ confirmado lendo o SQL.

| Tabela | Chave | Colunas principais | Relações |
|---|---|---|---|
| `profiles` | `id` (= `auth.users.id`, cascade) | `name`, `role` (`admin\|coordenador\|jornalista\|professor\|leitor`), `bio`, `city`, `interests[]`, `avatar` (só data URL de imagem ≤300 KB), `age_verified_at`, `badges[]` (≤8), `notify_live`, `created_at` | criada por trigger `handle_new_user` |
| `news` | `id` uuid | `category` (12 editorias + 7 disciplinas), `title`, `subtitle`, `image`, `author`, `body` jsonb array, `status`, `featured`, `date` (futuro = agendada), `kind` (8 + `aula`,`exercicios`), `verdict`, `live`, jsonb `sources/corrections/updates/timeline/people`, `chart`, `video` (ID 11 ou `channel:UC…`), `updated_at` (só trigger), `created_by`, `coauthors[]` (≤10), `editors[]` uuid (≤10), `division`, `edit_credits[]` (≤10), `tags[]` (≤10), `badges[]` (≤3) | `created_by`→`profiles`; `division`→`divisions` |
| `authors` | `id` | `name` único, `role`, `bio`, `avatar` (https ou caminho local), `columnist`, `official` | referenciado **por nome** em `news.author` (sem FK) |
| `news_versions` | `id` identity | `news_id`, `replaced_at`, `replaced_by`, `snapshot` jsonb | →`news` cascade; guarda as 20 últimas por matéria |
| `comments` | `id` | `news_id`, `user_id` (set null), `name`, `text` (≤2000), `date`, `edited_at` | →`news` cascade |
| `reports` | `id` | `subject`, `story` (≤8000), `anonymous`, `name`, `email`, `attachment` (legado), `attachments` jsonb (≤6) | arquivos no bucket `report-files` |
| `newsletter` | `email` | `created_at` | — |
| `news_views` | `news_id` | `count` | só `hit_news()` escreve |
| `favorites` | `(user_id, news_id)` | `created_at` | →`auth.users`, `news` |
| `role_changes` | identity | `target_*`, `old_role`, `new_role`, `changed_by*`, `changed_at` | só `set_member_role` grava |
| `audit_log` | identity | `at`, `actor_*`, `action`, `target_*`, `details` jsonb (≤4000 B) | só triggers/`audit()`/`log_account_event` |
| `site_settings` | `id=1` (check) | `lockdown`, `lockdown_message`, `changed_at`, `changed_by_name` | sem grants: só funções |
| `divisions` | `slug` | `name`, `description`, `sort`; linhas `jb`, `educa` | →`news.division` |
| `notifications` | identity | `user_id`, `kind` (`follow\|live\|security`), `title`, `body`, `url` (regex `pages/*.html`), `news_id`, `read_at` | máx. 100 por conta (trigger-função `notify_users`) |
| `push_subscriptions` | `endpoint` | `user_id`, `p256dh`, `auth`; endpoint só de serviços push conhecidos | gravada só por RPC; ≤10 por conta |
| `badges` | `slug` | `label`, `description`, `color` (6), `for_profiles`, `for_news`, `active`, `sort` | catálogo |
| `tags` | `slug` | `name`, `description` | catálogo |
| `follows` | `(user_id, news_id)` | `created_at` | ≤500 por conta |
| `site_visits` | `day` | `views`, `visitors` | `hit_site()` |

## Notas
- **Sem FK** entre `news.author`/`coauthors` e `authors`: referência por nome (case-insensitive via `util.sameName` no cliente). Risco de nomes órfãos.
- Checks de formato: imagens (`news_image_format`, `authors_avatar_format`, `profiles_avatar_format`), vídeo (`news_video_format`), anexos (`report_attachments_ok`), URLs de notificação.
- Colunas de `news` que o schema inicial não tinha (division, edit_credits, tags, badges) foram adicionadas por `alter table … add column if not exists` no final do 01 — o site tolera a ausência (`compat`, [[Camada-de-Dados-JB]]).
- Divergência: `reports.attachment` (legado) ainda existe e tem grant de insert; o site novo usa `attachments`.

## Migração 12 (04/12/2026)
| Tabela | Chave | Colunas principais | Acesso |
|---|---|---|---|
| `account_bans` | `id` | `user_id`, `user_label`, `reason` (3–500), `created_by(_name)`, `expires_at` (null = permanente), `revoked_at/_by_name`, `revoke_reason` | select só coordenação (`is_editor`); escrita só por `ban_account`/`unban_account` |
| `ip_blocks` | `id` | `network` (cidr), `reason`, `source_user`, `expires_at` (1–90 dias), `revoked_*` | select só admin; escrita só por `block_network`/`unblock_network` |
| `mfa_recoveries` | `id` | `user_id`, `status` (pendente/concluida/cancelada), `requested_at`, `available_at` (+24 h), `closed_at`; migração 17 (🔲): `needs_approval`, `approved_at`, `approved_by`, `approved_by_name` | sem grants (só funções) |
| `mfa_recovery_codes` (migração 17, 🔲) | `id` identity | `user_id` (→ `auth.users`, cascade), `code_hash` (bcrypt), `created_at` | RLS sem grants; só funções ([[Recuperacao-MFA-por-Email]]) |
| `captcha_passes` | `id` | `user_id`, `action` (comment/report), `created_at`, `used_at` (vale 5 min a partir de `created_at`, uma vez) | sem grants (só `captcha_grant`/gatilho) |
| `rss_sources` | `id` | `url` (https, única), `title`, `site_url`, `status` (pendente/aprovada/revogada), `active` (só se aprovada), `created/approved_by_name`, `last_sync_at`, `last_error`, `item_count` | anon/authenticated: só `id,title,site_url,status,active` de fontes aprovadas+ativas (fora do lockdown); o resto por `rss_sources_admin` |
| `rss_items` | `id` | `source_id`, `guid` (único por fonte), `title`, `link` (http/https), `summary` (≤600, texto), `author`, `published_at` | leitura pública das fontes aprovadas+ativas; escrita só por `rss_store` |

`site_settings` ganhou `educa_visible`, `decoration`, `banner_message` (≤200, sem `<`/`>`), `decoration_starts`, `decoration_ends`, `appearance_changed_at`, `appearance_changed_by` ([[Aparencia-do-Site]]). Migração 14 (🔲 não aplicada): `banner_style` (`'' | verde | vermelho | azul | dourado | grafite`).

## Migração 18 (✅ aplicada em 05/12/2026)
`reports`: check `reports_anonymous_blank` (`not anonymous or (name = '' and email = '')`) e gatilho `reports_protect` ([[Denuncias]]).
