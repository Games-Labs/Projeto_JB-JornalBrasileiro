---
tags: [funcionalidade, desempenho, listagens]
estado: parcial (servidor: notificações, contas; navegador: matérias)
atualizado: 2026-12-04
---

# Paginação

Helpers em `assets/js/storage.js`: `util.paginate(lista, página, tamanho)` e `util.pagerHTML(página, páginas, rótulo)` (Bootstrap `.pagination` com `.jb-pager`, botões de 36 px, `aria-current`, reticências, "Página X de Y").

| Lista | Onde | Tipo | Tamanho |
|---|---|---|---|
| Notificações (Central) | `central.js` → `Notifications.page()` (`range` + `count: exact`) | **servidor** | 20 |
| Contas (painel) | `admin.js::initUsers` → `admin_users(limit, offset)` | **servidor** | 25 |
| Editorias/seções (`news-list.js`) | 9 páginas | navegador, `?p=` na URL, destaque só na 1ª | 18 |
| Tag (`tag.js`) | `tag.html?t=` | navegador, `?p=` | 18 |
| Arquivo (`arquivo.js`) | agrupado por mês dentro da página | navegador, `?p=` | 60 |
| Matérias (painel) | `admin.js::initNews` | navegador | 20 |

**Por que as matérias ainda são no navegador**: a camada `JB.*` lê tudo de uma vez para o cache síncrono (`News.all()`), usado pela capa, busca, relacionadas e menu. Paginar no servidor exige mudar esse contrato — registrado em [[Pendencias-e-Debitos-Tecnicos]]. A paginação já reduz o DOM e o trabalho de pintura.
"Marcar todas como lidas" na Central agora vai ao servidor mesmo para notificações fora do cache do sino (50 mais recentes).
