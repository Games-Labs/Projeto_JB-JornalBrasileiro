---
tags: [arquitetura, referencia]
---

# Mapa de arquivos (versionados)

| Caminho | Papel |
|---|---|
| `index.html`, `404.html` | Capa; 404 (caminhos absolutos, servido em qualquer profundidade) |
| `pages/` (40 HTML) | Ver [[Paginas-e-Navegacao]] |
| `assets/js/` (22 arquivos) | `config` (chaves públicas), `storage` (dados/utils/modo local, 1621 l.), `supabase-backend` (1251 l.), `layout` (523), `motion`, `home`, `news-list`, `article`, `arquivo`, `autor`, `tag`, `sobre`, `educa`, `central`, `denuncias`, `auth`, `perfil`, `perfil-publico`, `seguranca`, `admin` (1080), `editor` (1070), `services` (383) |
| `assets/css/` | `style.css` (1290 l.), `motion.css` (135 l.) |
| `assets/vendor/` | Bootstrap 5.3.3 (css + bundle), supabase-js 2.120.0 |
| `assets/fonts/`, `assets/img/`, `assets/favicon/` | Fontes OFL, imagens (cat-*.svg para 9 editorias; `og-default.png` 1200x630; `institucional/*.webp` das páginas Sobre, Institucional e Denúncias; `fundo-denuncia.webp` da caixa de denúncia da capa, reduzida de `JB/Fundodenuncia.png`; `JB/*.png` originais não usados e **não versionados**), ícones + `site.webmanifest` |
| `functions/` | Cloudflare Pages Functions ([[Cloudflare-Functions]]); `api/verify.js` (CAPTCHA) e `api/rss.js` (RSS) desde 04/12/2026 |
| `supabase/` | 01 schema completo (espelha 04–12, 14 e 15), 02 seed, 03 promover admin, 04, 05, 06 exemplos, 07, 08, 09, 10, 11, 12, 13 (matérias de exemplo, opcional), 14 (cor da mensagem no topo) e 15 (manchete só pela coordenação) — 14 e 15 ainda não aplicadas ([[Migrations]]) |
| `sw.js` | Service worker ([[PWA-Service-Worker]]) |
| `_headers` | CSP e cache ([[CSP-e-Cabecalhos]]) |
| `exemplosecret.env` | Modelo de variáveis (sem segredos) ([[Segredos-e-Variaveis]]) |
| `docs/` | `DEPLOY.md`, `screenshot-home.png` e esta documentação |
| `README.md`, `LICENSE` | Documentação pública; PolyForm NC 1.0.0 |

## Não versionados (`.gitignore`)
`.env`, `.env.*`, `.dev.vars`, `/Temporario`, **`CLAUDE.md`**, **o próprio `.gitignore`**, `docs/.obsidian/`, `docs/Temporario/`.

> `CLAUDE.md` e `.gitignore` estão ignorados pelo git (`git check-ignore` confirma): nenhum dos dois entra em commit nem no deploy. Ver [[Divergencias-Docs-vs-Codigo]].

## Ausentes (confirmado)
`package.json`, `wrangler.toml`, `.github/`, configuração de lint, testes, `_redirects`.
