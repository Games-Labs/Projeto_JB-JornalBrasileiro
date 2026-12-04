---
tags: [infraestrutura, seo]
estado: implementado
---

# SEO e prévias de compartilhamento

Implementado por Functions ([[Cloudflare-Functions]]): canonical sem `.html`, Open Graph/Twitter Card, JSON-LD (`NewsMediaOrganization`, `WebSite`, `NewsArticle`/`OpinionNewsArticle`), `sitemap.xml`, `robots.txt`, `rss.xml`, imagem padrão `assets/img/og-default.png` (1200x630). Páginas `noindex`: conta e painel (a Function só emite canonical). Toda página pública precisa de `<meta name="description">`; toda página precisa de `theme-color`. `SOCIAL` (rodapé) deve coincidir com `SOCIAL` em `functions/_lib/seo.js`.
**Limitações**: fora do Cloudflare nada disto roda; prévia da matéria depende de o Supabase responder em 2 s; sitemap limitado a 5000 matérias; os rastreadores sociais guardam prévias por dias.
Redes oficiais citadas no código: Instagram, TikTok e YouTube de `jornalbrasileiro_ofc`.
