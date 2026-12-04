---
tags: [funcionalidade, admin]
estado: implementado
---

# Visitas e audiência

- **Leituras por matéria**: `JB.Views.hit(id)` em `article.js` (não em prévia) → RPC `hit_news` → `news_views`. Ranking "Mais lidas".
- **Visitas do site**: `JB.Visits.hit()` (`layout.js`, 1,5 s após carregar, **não** em admin/editor) → `hit_site(p_new)` (fuso America/Sao_Paulo); `p_new` = primeira visita do dia, só com consentimento `statistics` (`jb_visit_day`). Painel: `Visits.load/list`, `renderVisits` (7/14/30/90 dias), `site_visits`.
- Sem identificação de pessoas (só contagens). Sem limite de taxa (🟡 [[Vulnerabilidades-e-Riscos]]).
