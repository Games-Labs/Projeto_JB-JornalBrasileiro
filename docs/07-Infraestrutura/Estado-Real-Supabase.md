---
tags: [infraestrutura, supabase, verificado]
verificado_em: 2026-12-04
---

# Estado real do Supabase (verificado em 04/12/2026)

Leitura **somente consulta** (listar migrações, tabelas, advisors e `select` agregados; nada foi alterado, e nenhum dado pessoal foi copiado). Projeto `JornalBrasileiro`, região us-west-2, Postgres 17, status ACTIVE_HEALTHY, criado em 18/11/2026. Ver também [[Supabase-Projeto-e-Configuracao]] e [[Migrations]].

## Migrações aplicadas ✅
`jb_schema_inicial`, `jb_revoga_execute_funcoes_trigger`, `jb_auditoria_seguranca` (04), `jb_secoes_editoriais` (05), `jb_drop_news_kind_idx`, `jb_hierarquia` (07), `jb_seguranca` + `jb_seguranca_min_age_search_path` (08), `jb_editor_video_comentarios` (09), `throttle_150_por_10min`, `jb_equipe_selos_lockdown` (10), `11_divisoes_tags_notificacoes`, `11b_push_lotes_de_40`. Itens fora dos arquivos de `supabase/`: `jb_revoga_execute_funcoes_trigger`, `jb_drop_news_kind_idx`, `throttle_150_por_10min`, `jb_seguranca_min_age_search_path`, `11b_push_lotes_de_40` (o `01_schema.sql` já reflete os efeitos que li, ex.: limite de 150 e lotes de 40; não comparado linha a linha).

## Estrutura ✅
19 tabelas em `public`, **todas com RLS**; `site_settings` com 0 políticas (intencional: só funções). Buckets: `news-images` (público, 2 MB) e `report-files` (privado, 5 MB), conforme o SQL. Funções-chave existem (`my_role`, `set_member_role`, `set_lockdown`, `set_member_badges`, `hit_site`, `push_dispatch`, `notify_users`, `news_notify`, `push_gone`, `security_overview`, `confirm_age`, `delete_my_account`, `report_upload_ok`). Extensão `pg_net` instalada; **os 2 segredos do push existem no Vault** (`jb_push_hook_url`, `jb_push_hook_secret`).

## Dados (contagens)
27 matérias (todas publicadas; **0 do JB Educa**), 7 autores, 7 selos no catálogo, **0 tags**, 2 perfis (1 admin + 1 coordenador, ambos com idade confirmada e **MFA verificado**), 0 leitores/jornalistas/professores, 0 comentários, 0 denúncias, 0 inscritos na newsletter, 5 versões de matéria, 3 notificações, 1 matéria seguida, 2 aparelhos de push, 44 registros de auditoria, 6 dias de visitas.

## ⚠️ Modo lockdown LIGADO agora
`site_settings.lockdown = true`, ligado em 02/12/2026 17:31 UTC por um **admin** (auditoria `site.lockdown_on`). Antes houve vários liga/desliga em 29/11 pelo coordenador (testes, pelo padrão). Enquanto estiver ligado, visitantes veem a tela de "site fechado" e o banco não entrega conteúdo a não-equipe. A auditoria não altera isso; desligar é pelo painel (aba Segurança).

## Advisors de segurança
- `auth_leaked_password_protection` desativada (exige plano Pro; já era conhecido).
- 12 funções `SECURITY DEFINER` executáveis por `anon` e 23 por `authenticated`: as de ação (`hit_news`, `hit_site`, `public_profile`, `staff_profiles`, `site_status`, `push_gone` com segredo, `set_*`, `confirm_age`…) são intencionais; **o linter também aponta os helpers de política** (`account_ok`, `is_admin`, `is_editor`, `is_staff`, `my_role`, `site_locked`, `report_upload_ok`). Eles são concedidos de propósito (as políticas RLS os chamam como `anon`/`authenticated`), e só devolvem o cargo/estado do próprio chamador. O README diz que os avisos restantes são "intencionais", mas não lista esses helpers — ver [[Divergencias-Docs-vs-Codigo]].
- `rls_enabled_no_policy` em `site_settings`: intencional.
Advisors de performance: 3 índices ainda sem uso (`notifications_news_idx`, `follows_news_idx`, `news_editors_idx`), sem relevância com o volume atual.

## Não alcançável pelas ferramentas disponíveis
Configurações de Auth do painel (SMTP, template com `{{ .Token }}`, Redirect URLs, Turnstile, TOTP, Google, rate limits) **não** são lidas por essas ferramentas: continuam ❓ ([[Duvidas-Nao-Verificadas]]). O Cloudflare conectado lista só Workers (0) e não expõe projetos Pages/variáveis: segredos e URL de produção do Pages continuam ❓.

## Atualização 04/12/2026 (tarde)
- Migração **12** aplicada (`jb_contas_moderacao_config`) depois de ensaio revertido (76/76). Conferido em seguida: `site_status` anon devolve `educa: true`, decoração e mensagem vazias; nenhum `jb_captcha_hook_secret` no Vault (CAPTCHA de comentários/denúncias **ainda não exigido**); lockdown **continua ligado** (desde 02/12).
- Vault: `jb_push_hook_url` tinha o endereço de exemplo (as tentativas de push falharam com "Could not resolve hostname" no `pg_net`); **corrigido** para o endereço `/api/push` do site publicado. Segredos `VAPID_PRIVATE_KEY`/`PUSH_HOOK_SECRET` no Cloudflare continuam ❓ (a Function respondia 503).
- Security Advisor depois da 12: nenhum achado novo além dos já listados.

## Atualização 06/12/2026 (madrugada, UTC)
- Vault: `jb_captcha_hook_secret` **trocado pelo usuário** (01:54 UTC) por um valor de 43 caracteres base64url; o anterior (45 caracteres, 2 especiais) não batia com o Cloudflare. `captcha_required()` = verdadeiro; primeiro passe concedido e usado às 02:03 UTC.
- Push: `jb_push_hook_url` = `/api/push` do site publicado; `jb_push_hook_secret` com 43 caracteres. Até o redeploy, `/api/push` respondia 401; depois, 200 e push de teste com `sent: 2` (2 aparelhos FCM, contas da equipe).
- Lockdown **desligado** (`site_locked()` = falso). 2 matérias seguidas; 0 contas com `notify_live`.
