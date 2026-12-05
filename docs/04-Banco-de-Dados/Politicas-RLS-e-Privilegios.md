---
tags: [banco, seguranca, rls]
---

# Políticas RLS e privilégios

Fonte: `supabase/01_schema.sql` (linhas ~557–700, 956–1160, 1160–1900). Princípio: `revoke all` de `anon`/`authenticated` em cada tabela e `grant` só do necessário, **por coluna** nos inserts/updates; RLS filtra linhas. Em políticas usa-se `(select auth.uid())` / `(select public.is_editor())` para avaliar uma vez por consulta.

## Matriz (política permissiva)
| Tabela | anon | authenticated |
|---|---|---|
| `news` | lê `status='publicada' and date<=now()` | equipe lê tudo; insert/update conforme cargo (abaixo); delete só editor |
| `comments` | lê os de matéria publicada | insere (`user_id=auth.uid()`, matéria publicada); apaga o próprio ou editor; **update só `text`** do próprio |
| `reports` | — | insere (conta liberada); lê/apaga só editor |
| `newsletter` | insere `email` | insere; lê só editor |
| `news_views`, `authors`, `badges`, `tags`, `divisions` | lê | `authors`/`badges`: só editor escreve; `tags`: equipe cria, editor edita/exclui |
| `profiles` | — | lê o próprio (ou admin lê todos); update por coluna `name,bio,city,interests,avatar,notify_live` no próprio |
| `favorites`, `follows`, `notifications` | — | só o dono |
| `news_versions` | — | editor; jornalista/professor só das próprias/colaboradas; editor apaga |
| `role_changes`, `audit_log` | — | editor lê |
| `site_visits` | — | equipe lê |
| `push_subscriptions` | — | dono lê (`endpoint,created_at`); escrita só por RPC |
| `site_settings` | — | **sem grant**: só funções |

## Regras de escrita em `news`
- Editor (admin/coordenador): tudo.
- Jornalista: insere só com `created_by=auth.uid()` e status `rascunho|revisao|aprovada`; edita as que criou **ou** onde está em `editors`, só nesses status.
- Professor: igual, **só** `division='educa'`.
- Colunas gravadas pelo cliente: `grant insert/update (division, edit_credits, tags, badges)` extra + as do schema (o grant de `news` é de tabela completa insert/update/delete para `authenticated`; quem filtra é o RLS e os triggers).

## Políticas restritivas (valem junto com as permissivas)
- **`account_ok()`** (idade + MFA): `profiles` update, `favorites` insert/delete, `comments` insert/delete/update, `follows` insert.
- **Lockdown** (`not site_locked() or is_staff()`): `news` select, `comments`, `reports`, `newsletter`, `favorites`, `authors`, `news_views`, `profiles` update, `follows`.

## Storage
Ver [[Storage-Buckets]].

## Pontos de atenção
- `grant insert, update, delete on public.news to authenticated` é de **tabela inteira**; a restrição de colunas sensíveis (`created_by`, `updated_at`, `editors`) é feita por triggers, não por grant. ✅ funciona, mas depende dos triggers ([[Funcoes-e-Triggers]]).
- `anon` pode ler `news.created_by` e `editors` (UUIDs da equipe) porque o `select` em `news` é de tabela inteira. Risco baixo, registrado em [[Vulnerabilidades-e-Riscos]].
- `professor` entra em `is_staff()`. Até a migração 16 ele lia **todas** as matérias (inclusive rascunhos de outras divisões); com a 16 (✅ aplicada em 05/12/2026) a leitura dele fica no Educa (ver abaixo).
- `newsletter: assinar` e `comments`/`reports` têm só *throttle* (limite por janela), sem CAPTCHA.
- Teste de RLS descrito no README (transações revertidas) **não está no repositório**: [[Situacao-dos-Testes]].

## Migração 12 (04/12/2026)
- Banida, com sessão encerrada ou rede bloqueada ⇒ `my_role()` nulo ⇒ `account_ok()` falso ⇒ as restritivas já existentes recusam comentários, denúncias, favoritos etc. Nenhuma política nova foi necessária para isso.
- `account_bans`: select `is_editor()`; `ip_blocks`: select `is_admin()`; `mfa_recoveries` e `captcha_passes`: RLS ligado e **sem grants**.
- `rss_sources`: grant de select **só nas colunas** `id, title, site_url, status, active` para anon/authenticated, política de leitura só para aprovadas+ativas (e fora do lockdown, salvo equipe); a `url` e os metadados só por `rss_sources_admin()` (coordenação). `rss_items`: leitura das fontes aprovadas+ativas; sem escrita direta.
- CAPTCHA: gatilho BEFORE INSERT em `comments`/`reports` (não é política; recusa com "captcha" quando exigido).
- Conferido em produção com a chave anon: `admin_users` → 401/42501; `rss_sources?select=url` → 42501; `rss_items` e `site_status` → 200.

## Migração 16 (✅ aplicada em 05/12/2026)
`is_newsroom()` = `my_role() in (admin, coordenador, jornalista)`; `is_staff()` não muda.
- `news` select: `(publicada e data <= agora) or is_newsroom() or (my_role() = 'professor' and division = 'educa')`; a restritiva de lockdown usa o mesmo par (redação ou professor no Educa).
- `news_versions`: editor; ou equipe nas próprias/colaboradas **e** (redação ou matéria do Educa).
- `site_visits`: só `is_newsroom()` ([[Visitas-e-Audiencia]]).
- Restritivas de lockdown trocadas para `is_newsroom()`: `comments`, `favorites`, `follows`, `newsletter`, `profiles` (update), `reports`, `news_views`; leitura de `rss_items`/`rss_sources`; `report_upload_ok()`.
- Ficam com `is_staff()` de propósito: autores, `staff_profiles`, `public_profile`, tags e o envio de imagens (o editor do professor precisa deles, inclusive no lockdown).
- Escrita do professor já era só `division = 'educa'` (sem mudança).

## Migração 17 (✅ aplicada em 05/12/2026)
`mfa_recovery_codes`: RLS ligado e **nenhum grant** (nem leitura); só funções `security definer` ([[Recuperacao-MFA-por-Email]]). `mfa_codes_left(uuid)` sem execução para `anon`/`authenticated`. As RPCs novas (`mfa_codes_status`, `mfa_codes_generate`, `mfa_recovery_use_code`, `mfa_recovery_request(text)`, `mfa_recovery_decide`) só para `authenticated`.

## Migração 18 (✅ aplicada em 05/12/2026)
`reports`: check `reports_anonymous_blank` e gatilho `reports_protect` antes do insert (anexo tem de ser objeto de `report-files` com `owner_id` = a própria conta; anônima zera nome/e-mail, renomeia anexos, hora cheia, tira o dono no Storage) ([[Denuncias]]).
