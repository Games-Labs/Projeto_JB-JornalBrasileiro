---
tags: [funcionalidade, leitor]
estado: implementado
---

# Favoritos, histórico e Minha Central

- **Favoritos**: com conta, tabela `favorites`; visitantes ficam em `jb_favs` (localStorage) e são migrados no login (`guestFavs`/`Favs` em `supabase-backend.js`). Botão em `article.js` (`paintFav`).
- **Histórico**: `History.add` (`jb_history`, só com consentimento `preferences`, apagado se retirado).
- **Central** (`pages/central.html`, `central.js`, `noindex`): notificações (`#notificacoes`), matérias seguidas, favoritos, histórico (com "limpar"), recomendações, configurações de notificação (`paintSettings`, `Auth.setNotifyLive`).
- **Recomendações/Mais lidas**: ranking por leituras (`news_views`, `JB.Views`); o cálculo exato das recomendações não foi lido em detalhe (❓).
**Riscos**: histórico/favoritos de visitante são locais ao navegador; sem sincronização entre aparelhos.
Ver também [[Notificacoes-e-Push]] e [[Cookies-LGPD]].
