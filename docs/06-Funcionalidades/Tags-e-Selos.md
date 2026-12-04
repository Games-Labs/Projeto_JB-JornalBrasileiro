---
tags: [funcionalidade, editorial]
estado: implementado
---

# Tags e selos

- **Tags** (`tags` catálogo; `news.tags` ≤10; página `tag.html?t=`): equipe cria ao escrever, coordenação edita/exclui; trigger `news_clean_labels` descarta inexistentes; `tags_cleanup` remove ao excluir.
- **Selos de matéria** (`badges.for_news`; `news.badges` ≤3, `Badges.forNews()`): Exclusivo, Especial, Dados abertos (iniciais).
- **Selos de perfil** (`badges.for_profiles`; `profiles.badges` ≤8): Colaborador, Apoiador Oficial, Ajudante do Jornal, Repórter; dados por `set_member_badges`.
- Cores de `BADGE_COLORS` (accent, blue, green, orange, purple, gray). UI: `admin-selos-tags.html` (`initLabels`), `util.badgesHTML/profileBadgesHTML`, `JB.Tags`, `JB.Badges`.
- Auditoria: `audit_labels`. Selo do JB (equipe) e selo oficial de autor (`authors.official`) são conceitos distintos: `util.sealHTML(role)` / `officialSealHTML`.
**Atenção**: `JB.BADGES` (lista fixa antiga) coexiste com o catálogo no banco (`setBadgeCatalog`) — manter coerência ([[Pendencias-e-Debitos-Tecnicos]]).
