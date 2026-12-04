---
tags: [visao-geral, arquitetura]
---

# Modos de execução

O modo é decidido em `assets/js/storage.js`: `remote = URL https + chave presentes e sem "COLE_AQUI"` em `window.JB_CONFIG` (`assets/js/config.js`). Exposto como `JB.remote` / `JB.mode`.

| | **Supabase (produção)** ✅ | **Demonstração local** ✅ |
|---|---|---|
| Ativação | `config.js` preenchido (é o estado atual do repositório) | `config.js` com `COLE_AQUI` |
| Dados | Postgres via `supabase-js`; cache em memória | `localStorage` (`jb_news`, `jb_users`, …), semeado por `seed()` (17 notícias + amostras de seções + Educa + autores + admin demo) |
| Login | Supabase Auth (senha, Google, MFA) | **Simulado** (hash fraco); admin demo só existe aqui |
| Segurança real | RLS + privilégios por coluna ([[Politicas-RLS-e-Privilegios]]) | Nenhuma: não apresentar como segura |
| PWA / service worker | Registrado (só http/https) | Não |
| Funciona em `file://` | Login não confiável | Sim |
| Rodapé | normal | avisa que é demonstração |

## Regras
- Nunca descrever o localStorage como o local dos dados do portal publicado.
- No modo Supabase só ficam no navegador: `jb_theme`, `jb_a11y`, `jb_cookies`, `jb_history`, `jb_favs` (visitantes), `jb_drafts`, `jb_ext`, `jb_place`, `jb_visit_day`; em sessionStorage, `jb_recovery` e `jb_login_guard`. Chaves legadas do modo local são apagadas ao carregar (`supabase-backend.js`). Ver [[Cookies-LGPD]].
- `supabase-backend.js` **sobrescreve in place** os objetos `JB.*` criados por `storage.js`; as páginas chamam sempre `JB.*` e não sabem em que modo estão. Ver [[Camada-de-Dados-JB]].
- Rodar: abrir `index.html` (local) ou `npx serve .` (Supabase). Resetar o modo local: limpar o localStorage do site.
