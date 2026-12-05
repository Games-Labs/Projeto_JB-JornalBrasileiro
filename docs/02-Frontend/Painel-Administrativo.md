---
tags: [frontend, admin]
---

# Painel administrativo

Arquivos: `pages/admin.html` + `admin-{materias,autores,selos-tags,audiencia,comentarios,denuncias,equipe,seguranca}.html` (todas `noindex`), `assets/js/admin.js` (763 l.). `body[data-admin]` escolhe o módulo em `MODULES`.

| `data-admin` | Módulo | Quem vê | Resumo |
|---|---|---|---|
| geral | `initOverview` | equipe | Estatísticas, pendências (`renderTodo`), visitas (`renderVisits`) |
| materias | `initNews` | equipe | Tabela, filtros por status/tipo, "Só as minhas", ações do fluxo ([[Fluxo-Editorial]]), versões, ao vivo, correções |
| autores | `initAuthors` | editor* | CRUD de autores (inclui "oficial") |
| selos | `initLabels` | editor | Catálogo de selos e tags ([[Tags-e-Selos]]) |
| audiencia | `initAudience` | equipe | Leituras por matéria (`barChartHTML`) e visitas ([[Visitas-e-Audiencia]]) |
| comentarios | `initComments` | editor | Moderação ([[Comentarios]]) |
| denuncias | `initReports` | editor | Caixa com anexos (`fillAttachments`) ([[Denuncias]]) |
| equipe | `initTeam` | editor | Cargos e selos de perfil ([[Equipe-e-Cargos]]) |
| seguranca | `initSecurity` | editor | Visão geral, MFA da equipe, lockdown, auditoria, CAPTCHA no servidor, moderação ([[Lockdown-e-Auditoria]]) |
| usuarios | `initUsers` | editor (bloqueio de rede: admin) | Contas paginadas no servidor, detalhe, banir/retirar, bloqueio de rede ([[Moderacao-de-Contas]]) |
| aparencia | `initAppearance` | editor vê, admin salva | JB Educa visível, cartões de tema com o cordão real, períodos sugeridos, mensagem com contador, agenda, aviso de não salvo e prévia da capa real em iframe (computador/celular, claro/escuro) ([[Aparencia-do-Site]]) |
| rss | `initRss` | editor (aprovar: admin) | Fontes RSS: cadastrar, aprovar, ativar, sincronizar, remover ([[Integracoes-RSS]]) |

\* "editor" = coordenador/admin (`Auth.isEditor()`); jornalista/professor abrindo essas páginas veem aviso (`EDITOR_ONLY`).

## Comportamento ✅
- Navegação lateral `NAV` (grupos Redação, Conteúdo [+ Integrações RSS], Público [+ Contas e banimentos], Administração [+ Aparência do site]); lista de matérias paginada (20 por página); para professor o link "Escrever" vira "Novo material" (`?divisao=educa`).
- Nota de cargo (`ROLE_NOTES`) e **reconferência do cargo** ao focar e a cada 60 s: se mudou, `location.reload()`.
- Uploads de foto de autor: redução no canvas (WebP/JPEG) → Storage.
- Gate por `Auth.isStaff()`/`isEditor()`; **nunca** `isAdmin()` salvo funções exclusivas do admin. A autoridade real é o banco ([[Politicas-RLS-e-Privilegios]]).
- `data-page="admin"` desliga reveal de animações ([[Animacoes]]).
