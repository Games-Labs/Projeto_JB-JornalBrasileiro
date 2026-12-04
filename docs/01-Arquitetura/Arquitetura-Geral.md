---
tags: [arquitetura]
---

# Arquitetura geral

```
Navegador (HTML/CSS/JS estático, Bootstrap)
   │  supabase-js (chave publishable)            ┌─────────────────────────┐
   ├────────────────────────────────────────────►│ Supabase                │
   │                                             │  Postgres + RLS         │
   │                                             │  Auth (senha/Google/MFA)│
   │  /api/ext · /api/local                      │  Storage (2 buckets)    │
   ├───────────────┐                             └───────────▲─────────────┘
   │               ▼                                         │ pg_net + Vault
   │      Cloudflare Pages ── Functions (functions/) ◄───────┘ (push_dispatch → /api/push)
   │         serve os arquivos da raiz do repo ("/")
   │         _headers (CSP, cache) · 404.html
   └── sw.js (PWA, rede primeiro)
```

## Componentes
| Componente | Onde | Nota |
|---|---|---|
| Páginas HTML | `index.html`, `pages/*.html` (40 páginas), `404.html` | [[Paginas-e-Navegacao]] |
| Camada de dados | `assets/js/storage.js` + `supabase-backend.js` | [[Camada-de-Dados-JB]] |
| Montagem de layout | `assets/js/layout.js` | [[Layout-Cabecalho-Rodape]] |
| Scripts de página | `home`, `news-list`, `article`, `admin`, `editor`, … | [[Contrato-de-Pagina-e-Scripts]] |
| CSS/animação | `assets/css/style.css`, `motion.css`, `motion.js` | [[CSS-Temas-e-Acessibilidade]], [[Animacoes]] |
| Banco | `supabase/*.sql` | [[Tabelas]], [[Politicas-RLS-e-Privilegios]] |
| Edge | `functions/` | [[Cloudflare-Functions]] |
| PWA | `sw.js`, `assets/favicon/site.webmanifest` | [[PWA-Service-Worker]] |
| Cabeçalhos | `_headers` | [[CSP-e-Cabecalhos]] |

## Princípios confirmados
- **Sem build** nem módulos ES no navegador; sem `fetch` de arquivos locais; caminhos relativos (`data-root`). As Functions do Cloudflare são módulos ES (rodam no edge).
- **Leituras síncronas** a partir de um cache em memória; escritas otimistas com rollback e evento `jb:sync-error` (ver [[Supabase-Backend-JS]]).
- **Segurança no banco**, não no cliente: o JS só espelha permissões para a interface.
- Cabeçalho/rodapé renderizados **imediatamente**, sem esperar dados (regra após falha anterior: página em branco com Supabase lento).
- Serviços externos sempre via `/api/ext` (IP do leitor não chega ao terceiro). Ver [[Servicos-Externos]].

## Fluxos de dados principais
1. **Leitura**: `JB.ready` (notícias, autores, views, favoritos) → páginas renderizam de `JB.News.all()`. Em falha, `JB.loadError` + `util.errorHTML()`.
2. **Escrita editorial**: editor → `JB.News.save` → cache otimista → `sb.from('news')` → RLS + triggers (versões, auditoria, notificações). Ver [[Fluxo-Editorial]].
3. **Notificação**: trigger `news_notify` → `notify_users` → tabela `notifications` + `push_dispatch` (pg_net → `/api/push`). Ver [[Notificacoes-e-Push]].
4. **Compartilhamento/SEO**: Functions reescrevem o `<head>` com `HTMLRewriter`. Ver [[SEO-e-Previas]].
