---
tags: [arquitetura, frontend]
---

# Contrato de página e ordem dos scripts

## `<body>` ✅
`<body data-root="" | "../" data-page="..." data-category="..." data-kind="..." data-hero="1" data-filter="kind|verdict" data-division="educa" data-admin="...">`
- `data-root` prefixa caminhos de assets/links (`JB.util.root`). `index.html` usa raiz vazia; `pages/*` usa `../`.
- `data-page` identifica a página (menu ativo, lista `READING` do PWA, `admin` desliga animações de reveal).
- `data-category` / `data-kind` / `data-hero` / `data-filter` configuram `news-list.js` (ver [[Busca-e-Listagens]]).
- `data-division="educa"` → `JB.ui.setDivision` (tema verde). Ver [[JB-Educa]].
- `data-admin` escolhe o módulo em `admin.js` ([[Painel-Administrativo]]).

Containers vazios `#site-top` / `#site-bottom` recebem ticker, cabeçalho, rodapé, banner de cookies (injetados por `layout.js`). **Não escrever header/footer à mão.** Ver [[Layout-Cabecalho-Rodape]].

## Ordem dos scripts em toda página
1. `assets/vendor/bootstrap/bootstrap.bundle.min.js`
2. `assets/vendor/supabase/supabase.js`
3. `assets/js/config.js`
4. `assets/js/storage.js`
5. `assets/js/supabase-backend.js`
6. `assets/js/layout.js`
7. `assets/js/motion.js`
8. script da página

CSS: Bootstrap → `style.css` → `motion.css`. Script inline de tema no `<head>` de **toda** página (aplica `data-bs-theme`, `data-font`, `data-contrast`; hash sha256 registrado em `_headers`). Ver [[CSP-e-Cabecalhos]].

## Scripts de página (confirmados pelas tags `<script>`)
| Script | Páginas |
|---|---|
| `home.js` (+ `services.js`) | `index.html` |
| `news-list.js` | noticias, politica, economia, esportes, investigacao, ao-vivo, entrevistas, opiniao, verificacao |
| `article.js` | noticia |
| `arquivo.js` · `autor.js` · `tag.js` · `sobre.js` · `educa.js` | arquivo · autor · tag · sobre · educa |
| `services.js` | tempo, cotacoes, futebol, hoje-na-historia (e capa) |
| `central.js` · `denuncias.js` · `perfil.js` · `perfil-publico.js` · `seguranca.js` | páginas homônimas |
| `auth.js` | login, cadastro, recuperar-senha, redefinir-senha |
| `admin.js` | admin.html e `admin-*.html` |
| `editor.js` | editor.html (`data-page="admin"`, sem `data-admin`) |
| (nenhum) | institucional, offline |

## Regras ao criar página nova
- Incluir o script inline de tema byte a byte (hash em `_headers`).
- Páginas públicas: `<meta name="description">`; páginas de conta/painel: `<meta name="robots" content="noindex">` (as Functions de SEO leem isso).
- `<meta name="theme-color">` em toda página.
- Sem handlers inline (`onclick`) nem JS inline: CSP bloqueia. Usar `addEventListener`/`data-*`.
- Forms com credenciais ou denúncias: `method="post"` e listener `submit` registrado **sincronamente** (não dentro de promise), para nunca enviar dados na URL.
- Cuidado com `form.name`/`form.title` (sombreamento): usar `form.elements.X`.
- Adicionar a rota ao `SECTIONS` de `functions/sitemap.xml.js` se for pública.
