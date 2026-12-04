---
tags: [banco, migrations]
---

# Migrations (`supabase/`)

`01_schema.sql` (1906 l.) é a instalação **completa e atual** e já incorpora 04–11. A primeira metade usa `create table` sem `if not exists` (não repetir em projeto usado; ver "Recomeçar do zero" em `docs/DEPLOY.md`); o bloco final (migração 11) é idempotente.

| Arquivo | Para projetos antigos | Conteúdo |
|---|---|---|
| `01_schema.sql` | instalação nova | tudo |
| `02_seed.sql` | opcional | 17 notícias de demonstração (insert direto) |
| `03_promover_admin.sql` | sempre, 1× | `update profiles set role='admin' where id = (select id from auth.users where email = '…')` — **trocar o e-mail marcador**. A consulta final de conferência lista só admin/coordenador/jornalista (não inclui professor) |
| `04_auditoria_seguranca.sql` | 1º | privilégios mínimos por coluna, índices, RLS otimizado |
| `05_secoes_editoriais.sql` | 2º | `kind`, `verdict`, `live`, jsonb extras, `authors`, `news_versions`, agendamento |
| `06_exemplos_secoes.sql` | opcional | autores/matérias de exemplo (gerado a partir de `sectionSamples()` em `storage.js`; manter sincronizados). Parte 2 = Educa + tags (exige 11) |
| `07_hierarquia.sql` | 3º | cargos coordenador/jornalista, `created_by`, `role_changes`, `set_member_role`, perfis públicos |
| `08_seguranca.sql` | 4º | `my_role` com MFA/idade, `audit_log`, `confirm_age`, throttles, formatos de imagem, `security_overview` |
| `09_editor_video_comentarios.sql` | 5º | `news.video`, edição do próprio comentário |
| `10_equipe_selos_lockdown.sql` | 6º | selos, `official`, `coauthors`, `editors`, lockdown, `report-files` |
| `11_divisoes_tags_notificacoes.sql` | 7º | divisões, professor, `edit_credits`, `tags`/`badges`, `follows`, `notifications`, push, `site_visits` |
| `12_contas_moderacao_config.sql` | 8º | sessões (`my_sessions`…), recuperação do MFA por e-mail, `account_bans`/`ip_blocks`, `my_role` com sessão viva/banimento/rede, CAPTCHA no servidor (`captcha_passes`), aparência em `site_settings`, `rss_sources`/`rss_items`, `security_overview` ampliado |

## Estado no ambiente real
- ✅ **Verificado em 04/12/2026** no projeto real: todas aplicadas (01→11 e mais 5 migrações extras que não têm arquivo em `supabase/`: ver [[Estado-Real-Supabase]]).
- ✅ **12 aplicada em 04/12/2026** (nome `jb_contas_moderacao_config`), depois de um ensaio completo numa transação revertida (76 checagens de RLS/permissões/fluxos, 0 falhas; conferido que nada persistiu e que o lockdown continuou ligado). Security Advisor sem achados novos.
- Materiais de exemplo do Educa **não** estão no banco publicado (confirmado: 0 matérias `educa`, 0 tags).
- Sem as migrações o site continua no ar degradado (`compat`), exceto: sem 05 e 07 não carrega notícias; **sem a 10, visitantes ainda comentam/denunciam sem conta** pelo banco (DEPLOY.md).
- Atenção ao 08: depois dele a equipe inteira (inclusive admin) só tem poderes após confirmar idade e ativar MFA.

## Regras ao criar migração nova
1. Escrever o arquivo `NN_nome.sql` idempotente **e** espelhar no fim de `01_schema.sql`.
2. Atualizar `compat()` em `supabase-backend.js` se a coluna nova entrar em `select` ([[Camada-de-Dados-JB]]).
3. Revisar grants por coluna e políticas; incluir restritivas de `account_ok`/lockdown quando couber.
4. Atualizar [[Tabelas]], [[Politicas-RLS-e-Privilegios]], `README.md` e `docs/DEPLOY.md`.
5. Testar com `DO` revertido (trocar `role`/`request.jwt.claims`; limpar claims antes de promover, senão o trigger de proteção reverte).
