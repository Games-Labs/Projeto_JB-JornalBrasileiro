---
tags: [funcionalidade, painel, rss, cloudflare]
estado: implementado (Function testada em Node com feeds reais; sincronização no Cloudflare ❓)
atualizado: 2026-12-04
---

# Integrações RSS ("De outras publicações")

**Onde**: painel `pages/admin-rss.html` (`initRss()`), capa `index.html` (`#home-rss`, `home.js`), Function `functions/api/rss.js`, `JB.RSS` em `supabase-backend.js`.
**Fluxo** (aprovação obrigatória):
1. Coordenação cadastra (URL https, nome, site): entra **pendente** e inativa (`rss_add_source`, máx. 50 fontes).
2. **Só administrador** aprova ou revoga (`rss_review`). Revogar desativa e **apaga os itens**.
3. Coordenação ativa/desativa (`rss_toggle`, só aprovadas) e clica "Sincronizar agora" → `POST /api/rss {source}` com o token da conta.
4. A Function confere permissão (`rss_sources_admin`), exige fonte aprovada+ativa, baixa o feed com limites (só https, sem IP interno/numérico/nomes locais, ≤3 redirecionamentos conferidos, 8 s, 1,5 MB), lê RSS 2.0/Atom sem DOM e grava por `rss_store`, que **valida de novo** (texto puro, links http/https, tamanhos) e guarda os 100 últimos.
5. A capa mostra até 8 manchetes com fonte e data, **link para a origem** (`rel="noopener noreferrer nofollow"`, nova aba, aviso para leitor de tela). Nada do feed vira HTML.

**Tabelas**: `rss_sources` (anon lê só `id,title,site_url,status,active`, nunca a URL; linhas só aprovadas+ativas e fora do lockdown), `rss_items` (leitura pública das fontes aprovadas+ativas). Auditoria `rss.create/approve/revoke/on/off/delete`.
**Não faz**: sincronização automática (sem agendador; é manual pelo painel) — ver [[Pendencias-e-Debitos-Tecnicos]].
**Riscos**: conteúdo de terceiros (só título/resumo em texto e link); `rss_store` pode ser chamado direto por alguém da coordenação com itens inventados, mas tudo é revalidado e só fica em fonte aprovada por admin.
