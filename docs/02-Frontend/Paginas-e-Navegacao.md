---
tags: [frontend, paginas]
---

# Páginas e navegação

Contrato de `<body>` e scripts: [[Contrato-de-Pagina-e-Scripts]]. Menu e rodapé: [[Layout-Cabecalho-Rodape]].

## Públicas (indexáveis)
| Página | `data-page` | Script | Observação |
|---|---|---|---|
| `index.html` | inicio | `home.js`, `services.js` | Capa (redesenho de 05/12/2026): manchete em destaque (`.lead-story.has-photo`: título sobre a foto; `.no-photo`: só tipográfica; decide `util.hasPhoto`), 3 chamadas (`#front-tops`), linha do tempo das últimas (`#latest-news`), mais lidas, ao vivo, resumo do dia, especial, serviços, blocos por editoria, opinião, checagens, mais notícias, canal de denúncias com foto (`.wb-photo`); saudação por hora (`greet`, 60 s); `fitExcerpt` só no editorial |
| `pages/noticias.html` | noticias | `news-list.js` | Listagem + filtros; `?cat=` vira página da editoria |
| `politica`, `economia`, `esportes`, `investigacao` | idem | `news-list.js` (`data-category`, `data-hero`) | Editorias com destaque |
| `ao-vivo`, `entrevistas` | aovivo, entrevistas | `news-list.js` (`data-kind`) | |
| `opiniao` | opiniao | `news-list.js` (`data-kind="editorial,opiniao,analise"`, `data-filter="kind"`) | Colunistas |
| `verificacao` | verificacao | `news-list.js` (`data-kind="checagem"`, `data-filter="verdict"`) | Filtro por veredito |
| `noticia.html?id=` | noticias | `article.js` | Matéria; Function `noticia.js` injeta OG/JSON-LD |
| `arquivo.html` | arquivo | `arquivo.js` | Agrupa por mês |
| `autor.html[?nome=]` | autor | `autor.js` | Equipe e colunistas / perfil de autor |
| `tag.html[?t=]` | tag | `tag.js` | Assuntos |
| `educa.html` | educa | `educa.js` | Divisão JB Educa + calculadora de Bhaskara |
| `sobre.html` | sobre | `sobre.js` | Aberta pelo logotipo |
| `denuncias.html` | denuncias | `denuncias.js` | Requer conta |
| `institucional.html` | institucional | — | Políticas, expediente, LGPD, cookies (`#cookies`) |
| `tempo`, `cotacoes`, `futebol`, `hoje-na-historia` | idem | `services.js` | [[Servicos-Tempo-Cotacoes-Futebol]] |

## Conta e painel (`noindex`)
`login` (Entrar **e** Criar conta em abas, `?aba=cadastro`; desde 05/12/2026), `cadastro` (só redireciona para `login.html?aba=cadastro`, sem script), `recuperar-senha`, `redefinir-senha` (`auth.js`, `data-page="login"`); `perfil` (`perfil.js`); `perfil-publico?id=` (`perfil-publico.js`); `central` (`central.js`); `seguranca` (`seguranca.js`); `offline` (sem script); `admin.html` + 11 `admin-*.html` (`admin.js`; novas em 04/12/2026: `admin-usuarios`, `admin-aparencia`, `admin-rss`); `editor.html[?id=]` (`editor.js`).

## Navegação e redirecionamentos
- O Cloudflare serve `.html` também sem extensão (canonical usa a forma curta; `functions/_lib/seo.js::canonicalUrl`).
- `layout.js`: com conta não liberada → aviso `.account-notice`; com MFA pendente (`mfaState()==='challenge'`) → redireciona a `seguranca.html` (`?next=`). Ver [[Autenticacao-e-MFA]].
- Em lockdown, não-equipe vê tela de bloqueio em qualquer página exceto `login|recuperar-senha|redefinir-senha|seguranca|offline`. Ver [[Lockdown-e-Auditoria]].

## Atualização 04/12/2026
- `seguranca.html`: seções "Dispositivos conectados" ([[Sessoes-e-Dispositivos]]) e "Recuperar o acesso sem o app autenticador" ([[Recuperacao-MFA-por-Email]]); `?recuperar=1` abre o fluxo direto (link do e-mail).
- `index.html`: seção "De outras publicações" (`#home-rss`, só aparece com itens) ([[Integracoes-RSS]]).
- `noticia.html`/`denuncias.html`: widget do CAPTCHA no formulário ([[CAPTCHA-Comentarios-e-Denuncias]]).
- Listas paginadas: editorias/seções, tag, arquivo, Central (notificações), painel de matérias ([[Paginacao]]).
- `sobre.html`, `institucional.html`, `denuncias.html`: imagens novas em WebP (`assets/img/institucional/`, dois tamanhos por `srcset` ou por largura no CSS). Os PNG originais estão em `assets/img/JB/` (≈2 MB cada; não usados pelas páginas).
