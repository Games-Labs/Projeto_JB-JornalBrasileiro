---
tags: [banco, migrations]
---

# Migrations (`supabase/`)

`01_schema.sql` (3514 l.) é a instalação **completa e atual** e já incorpora 04–18 (os blocos 12–18 ficam no fim, cada um com o cabeçalho "Migração NN"). A primeira metade usa `create table` sem `if not exists` (não repetir em projeto usado; ver "Recomeçar do zero" em `docs/DEPLOY.md`); o bloco final (migração 11) é idempotente.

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
| `13_noticias_editorias.sql` | opcional | 93 matérias fictícias: completa as 12 editorias do jornal com 5 publicadas cada e acrescenta 5 **agendadas** por editoria (data futura, 06–20/12/2026). Exige 11 (`news.division`). Idempotente (compara pelo título). Aplicado no Supabase em 05/12/2026; **não** está no modo local (`storage.js`) |
| `14_cor_mensagem_topo.sql` | 9º | `site_settings.banner_style` (paleta fixa, check), `site_status`/`site_appearance` com a cor, `set_site_appearance` com 6º parâmetro `p_banner_style` (a assinatura de 5 é **removida**; grants refeitos). ✅ **Aplicada em produção em 05/12/2026** (depois do ensaio; conferido: valores da aparência mantidos, `banner_style` vazio, a assinatura de 5 parâmetros removida, `anon` sem execução). O site publicado antes dela continua compatível (a chamada com 5 argumentos nomeados cai na função nova) |
| `15_manchete_so_coordenacao.sql` | 10º | gatilho `news_guard_featured`: pela API, quem não é coordenador/admin não muda `news.featured` (valor ignorado, sem erro). ✅ **Aplicada em produção em 05/12/2026** (gatilho presente; 1 manchete) |
| `16_professor_so_educa.sql` | 11º | `is_newsroom()` (admin, coordenador, jornalista); leitura de `news`/`news_versions` do professor só na divisão `educa` (fora as publicadas); `site_visits` só a redação; no lockdown só a redação passa (o professor continua com o Educa). 🔲 **Não aplicada** (ensaio em transação desfeita ok) |
| `17_mfa_codigos_recuperacao.sql` | 12º | `mfa_recovery_codes` (hash bcrypt, sem grants), `mfa_codes_status/generate`, `mfa_recovery_use_code`; `mfa_recovery_request(p_password)` (a versão sem argumento é **removida**: exige deploy do front junto), aprovação do admin para equipe (`mfa_recovery_decide`, colunas `needs_approval/approved_*`), `admin_user_detail` com `mfa_codes`. 🔲 **Não aplicada** |
| `18_denuncias_anonimas.sql` | 13º | check `reports_anonymous_blank`, gatilho `reports_protect` (anexo precisa ser da própria conta; na anônima: nome/e-mail vazios, anexos `anexo-N.ext` sem dono no Storage, hora cheia), passe do CAPTCHA de denúncia apagado ao ser usado. 🔲 **Não aplicada** |

## Estado no ambiente real
- ✅ **Verificado em 04/12/2026** no projeto real: todas aplicadas (01→11 e mais 5 migrações extras que não têm arquivo em `supabase/`: ver [[Estado-Real-Supabase]]).
- ✅ **12 aplicada em 04/12/2026** (nome `jb_contas_moderacao_config`), depois de um ensaio completo numa transação revertida (76 checagens de RLS/permissões/fluxos, 0 falhas; conferido que nada persistiu e que o lockdown continuou ligado). Security Advisor sem achados novos.
- ✅ **14 e 15 aplicadas em 05/12/2026** (`apply_migration`, nomes `14_cor_mensagem_topo` e `15_manchete_so_coordenacao`), na ordem, depois de conferir os SQLs e ensaiar.
- 🔲 **16, 17 e 18 ensaiadas em 05/12/2026** numa única transação desfeita no projeto real (professor/jornalista/leitor/admin fictícios; todas as checagens ok; depois conferido que nada persistiu). **Aplicar só com autorização e junto do deploy do front** (a 17 troca a assinatura de `mfa_recovery_request`). Ordem: 16 → 17 → 18.
- Materiais de exemplo do Educa **não** estão no banco publicado (confirmado: 0 matérias `educa`, 0 tags).
- Sem as migrações o site continua no ar degradado (`compat`), exceto: sem 05 e 07 não carrega notícias; **sem a 10, visitantes ainda comentam/denunciam sem conta** pelo banco (DEPLOY.md).
- Atenção ao 08: depois dele a equipe inteira (inclusive admin) só tem poderes após confirmar idade e ativar MFA.

## Regras ao criar migração nova
1. Escrever o arquivo `NN_nome.sql` idempotente **e** espelhar no fim de `01_schema.sql`.
2. Atualizar `compat()` em `supabase-backend.js` se a coluna nova entrar em `select` ([[Camada-de-Dados-JB]]).
3. Revisar grants por coluna e políticas; incluir restritivas de `account_ok`/lockdown quando couber.
4. Atualizar [[Tabelas]], [[Politicas-RLS-e-Privilegios]], `README.md` e `docs/DEPLOY.md`.
5. Testar com `DO` revertido (trocar `role`/`request.jwt.claims`; limpar claims antes de promover, senão o trigger de proteção reverte).
