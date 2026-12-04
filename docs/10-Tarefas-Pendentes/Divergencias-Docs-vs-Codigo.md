---
tags: [pendencias, auditoria]
---

# Divergências entre documentação e código

| #   | Documento diz                                                                  | Código mostra                                                                                                                           | Ação sugerida                                                      |
| --- | ------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| 1   | `CLAUDE.md`: "Admin uploads are resized (≤1200 px JPEG)"                       | `admin.js`/`editor.js` geram **WebP 0,82** (JPEG só se o navegador não gerar WebP)                                                      | corrigir CLAUDE.md                                                 |
| 2   | `CLAUDE.md`: `schema.news` 2 = com 10's `coauthors,editors` (máx.)             | `supabase-backend.js`: `schema = { news: 3, … }` (nível 3 inclui colunas da 11)                                                         | atualizar a descrição                                              |
| 3   | `CLAUDE.md` "checked into the codebase"; README fala em `.gitignore` do `.env` | `CLAUDE.md` e o próprio `.gitignore` estão **ignorados pelo git** (`git check-ignore`)                                                  | decidir versionar ou documentar como local                         |
| 4   | `.gitignore` anterior: `docs\.obsidian` / `docs\Temporario`                    | barra invertida não funciona no git; as pastas apareciam não rastreadas                                                                 | **corrigido nesta tarefa** (`docs/.obsidian/`, `docs/Temporario/`) |
| 5   | README numeração dos requisitos: dois itens "15", "17"→"19" fora de ordem      | só texto                                                                                                                                | corrigir numeração                                                 |
| 6   | README: "17 notícias de demonstração" no seed local e no `02_seed.sql`         | `02_seed.sql` tem 17 inserts; o modo local semeia 17 + amostras de seções + Educa                                                       | ok, só esclarecer                                                  |
| 7   | README/DEPLOY: segurança "validada" por baterias de teste                      | nenhum teste está versionado                                                                                                            | [[Situacao-dos-Testes]]                                            |
| 8   | `03_promover_admin.sql`: conferência lista só admin/coordenador/jornalista     | cargo `professor` existe desde a 11                                                                                                     | incluir professor                                                  |
| 10  | README: avisos do Advisor restantes são só as funções de ação                  | o Advisor também lista os helpers `account_ok/is_admin/is_editor/is_staff/my_role/site_locked/report_upload_ok` (intencionais)          | completar a lista no README/DEPLOY                                 |
| 11  | Banco real tem 5 migrações sem arquivo em `supabase/`                          | repositório não as contém como arquivos                                                                                                 | versionar                                                          |
| 9   | `DEPLOY.md` "Recomeçar do zero" dropa tabelas até `site_settings` etc.         | não inclui `divisions`, `notifications`, `push_subscriptions`, `badges`, `tags`, `follows`, `site_visits` nem as funções da migração 11 | atualizar o roteiro de reset                                       |

| 12 | `seguranca.html` dizia "Perdeu o aparelho? Peça a um administrador… pelo painel do Supabase" e DEPLOY dizia o mesmo | desde 04/12/2026 há recuperação pelo e-mail com espera de 24 h | **corrigido** (página e DEPLOY) |
| 13 | DEPLOY "Limites conhecidos": comentários/denúncias sem CAPTCHA no servidor e "sem paginação" | `/api/verify` + gatilho `captcha_consume` (exigido após os segredos) e listas paginadas | **corrigido** no DEPLOY |
| 14 | Nota anterior de Notificações: "Cloudflare ❓" como única pendência do push | o Vault também estava errado (`jb_push_hook_url` com o endereço de exemplo) | **corrigido** no Vault e nas notas |
| 15 | DEPLOY "Recomeçar do zero" sem as tabelas/funções da 11 e da 12 (ver #9) | — | **corrigido** (bloco novo no roteiro) |
