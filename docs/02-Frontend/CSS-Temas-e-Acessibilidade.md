---
tags: [frontend, css, acessibilidade]
---

# CSS, temas e acessibilidade

Arquivos: `assets/css/style.css` (~1490 l., organizado por componente desde 05/12/2026), `assets/css/motion.css` (135 l.). Ordem: Bootstrap → style → motion. Sobrescrever variáveis do Bootstrap em vez de lutar com especificidade. **Sem reset global** e sem mudar a ordem de carga (já quebrou o layout).

## Tokens ✅ (documentados no CSS e no CLAUDE.md)
`--jb-accent` #941F2B, `--jb-ink`, `--jb-paper`, `--jb-card`, `--jb-muted`, `--jb-rule`, `--jb-accent-fill` (fundos com texto branco); cores de editoria `--cat-*` (classe `cat-<categoria>`, `util.catTag`); Esportes usa `--cat-esportes-text` (o laranja da marca reprova em 4,5:1). **As 12 editorias têm cor própria** (05/12/2026: Infraestrutura marrom, Brasil dourado, Mundo ciano, Educação índigo, Saúde rosa, Meio Ambiente verde, Cultura violeta; antes caíam todas no vermelho da marca na barra lateral): cada uma com variante clara (≥4,5:1 sobre `--jb-paper`), escura (≥5:1 sobre `#242424`) e de alto contraste claro/escuro; sem token `-text` separado. O vermelho (`--cat` padrão) ficou só para o que não é editoria. Usar tokens, não hex. Toda cor nova precisa de variante **escura** e de **alto contraste**.

## Tema e preferências
- `data-bs-theme="dark"` em `<html>` definido por script inline no `<head>` de cada página (evita flash) e alternado por `JB.Theme`.
- O mesmo script aplica `jb_a11y`: `data-font` 1–3 (escala via `--jb-fs`) e `data-contrast="high"`; gerido por `JB.A11y` + controles do `layout.js` (`JB.ui.paintA11y()` após renderizar novos).
- Movimento reduzido = `prefers-reduced-motion` do SO **ou** `A11y.motion` → `html[data-motion="reduce"]` (definido por `storage.js`, não pelo script inline). Ver [[Animacoes]].
- O script inline precisa ser idêntico em todas as páginas: seu sha256 está em `_headers` (se mudar uma vírgula, recalcular; comando em `docs/DEPLOY.md`). Ver [[CSP-e-Cabecalhos]].

## Divisão Educa
`html[data-division="educa"]` redefine `--jb-accent*` com os tokens `--educa*` (verde).

## Acessibilidade implementada ✅/❓
- ✅ Link "Pular para o conteúdo", tamanho de texto e alto contraste (rodapé e menu), `alt` via `util.imgSrc`/`avatarHTML`, gráficos sempre com valores escritos e tabela equivalente (`util.chartHTML`).
- ❓ Auditoria formal (WCAG) não encontrada no repositório.

## Atualização 04/12/2026
- Decorações: tokens `--deco-1..3` (enfeite) e `--deco-fill` (fundo com texto branco ≥ 4,5:1) por `:root[data-decoration=…]` e por `[data-deco=…]` (prévia do painel), com variante escura; no alto contraste a faixa some e a etiqueta da mensagem usa `--jb-bar`. Animação só no Natal, desligada com `prefers-reduced-motion` e `data-motion="reduce"`.
- Novos blocos: `.site-banner`, `.jb-pager` (botões 36 px), `.session-list`, `.recovery-box`, `.acct-*` (painel de contas), `.rss-source`, `.rss-list`, `.deco-preview`, `.educa-off`; variantes de alto contraste com borda de 2 px.
- `#relato` (denúncias): `min-height` 150 px, `max-height` 400 px, `resize: vertical`.
- Conferido sem rolagem horizontal em 320/390/1500 px (modo local, capa decorada e painel de contas) ([[Situacao-dos-Testes]]).

## Redesign P1 + P2 (05/12/2026) ✅
**Organização por componente** (índice no cabeçalho do arquivo): 0 Fontes · 1 Tokens (claro, escuro, alto contraste, Educa, Futebol, decorações, Google) · 2 Base e Bootstrap · 3 Moldura (ticker, cabeçalho, menus, rodapé, cookies, mensagem) · 4 Componentes (títulos, rótulos, cartões e superfícies, avatares, estados, mídia) · 5 Páginas (capa, listagens, matéria, conta, denúncias, serviços, Sobre, Educa, perfis, painel, editor, lockdown) · 6 Aparência (temas sazonais) · 7 Alto contraste · 8 Impressão. Cada componente traz junto as suas variantes de tela e de movimento. A reorganização foi feita por script e conferida por comparação de estilos computados (abaixo): mesmo resultado na tela.
- **Regra de cascata**: as regras de alto contraste (seção 7) e de impressão (8) vêm depois de tudo; uma lista de seletores que mistura componentes fica na seção do último deles. Ao criar regra nova, ponha-a na seção do componente; se ela precisar vencer outra de mesma especificidade, ela tem de vir depois.
- **Tokens novos**: raios `--jb-radius-xs/sm/(base)/md/lg/pill` (4/6/8/10/12/999 px); `--jb-ring` (anel de foco); rótulos em caixa alta `--jb-fs-micro`/`--jb-fs-label`/`--jb-fs-kicker` com `--jb-track-*`; `--jb-accent-fill-hover` e `--educa-fill-hover` (hover dos botões cheios; mais claro no escuro); `--jb-on-bar-hover`; `--jb-ok`/`--jb-warn`/`--jb-gray-fill`; `--jb-media-bg`, `--jb-qr-bg`; `--fut-on`; `--google-*` (cores exigidas pela marca, com variante escura). **Não há mais hex solto nas regras** (exceto a máscara da rosca e a impressão).
- **Superfície base**: uma regra no início da seção 4.3 dá fundo de cartão, borda fina e raio de painel a 27 caixas (`.panel-box`, `.news-card`, `.svc-card`, `.auth-card`, `.editor-panel`…); cada componente só acrescenta o que tem de próprio. Mudar a aparência de todas as caixas = mudar essa regra.
- **Rótulos**: cheio = estado ou mídia (Ao vivo, checagem, Vídeo); contorno = formato (Reportagem; Opinião/Análise/Editorial deixaram de ser pílula cinza cheia); a editoria é o texto colorido. `.card-badges` é `inline-flex`: em bloco comum (lista "Últimas Publicações", destaques) selo e editoria ficam na mesma linha; em cartões em coluna nada muda.
- **Transições curtas** usam `var(--jb-motion-fast, .18s)` (token de `motion.css`, com valor de reserva); zoom de imagem e ícone do tema continuam mais lentos.
- **Correções de responsividade**: `.form-select { max-width: 100% }` e `.admin-filter { min-width: 0 }` (Matérias e Segurança do painel passavam da tela em 320 px); entre 1400 e 1599 px o menu tem margem e respiro lateral menores e a busca 120 px (o JB Educa, com nome de logo mais longo, empurrava "Entrar" para fora em 1440 px); o botão do menu lateral tem `flex-shrink: 0` (sem isso ele era espremido quando o cabeçalho aperta).
- **Alto contraste no JB Educa**: o filete do rodapé e do aviso de cookies agora é branco como no resto do site (antes ficava verde-escuro sobre preto porque a regra do Educa vencia por ordem).
- **Botão do Google**: o foco por teclado no tema escuro usava as cores do tema claro; agora usa as do hover escuro.

## Redesign, entrega 1: capa (05/12/2026) ✅
Referência: protótipo aprovado pelo responsável (capturas em `docs/Temporario/capturas/`, privado).
- **Manchete** (seção 5.1): com foto própria, a foto ocupa a largura e o título fica sobre `--jb-scrim` (sombra escura) em `--jb-on-photo`; no celular (< 768 px) a foto vai de ponta a ponta e o texto fica no papel. Sem foto própria (`util.hasPhoto` falso: a imagem de reserva da editoria não conta), manchete só tipográfica com o filete da editoria. Alto contraste: sombra preta sólida.
- **Primeira dobra**: `.front-tops` (1 chamada grande + 2) e `.front-latest` (linha do tempo: horário, ponto na cor da editoria, título em serifa); a partir de 1200 px ficam lado a lado.
- **Editoria** (`.category-tag`): texto colorido em negrito, **caixa normal**, em todo o portal.
- **Cartão de notícia** (`.news-card`): sem caixa nem borda (saiu da regra de superfície); foto 3:2 com cantos arredondados, título em serifa 1.2rem. Grades de cartões têm espaço vertical maior (`.row:has(> [class*="col"] > .news-card)`, `--bs-gutter-y: 2.75rem`); o espaço horizontal continua o do Bootstrap (aumentá-lo fazia a grade passar 4 px da tela).
- **Blocos por editoria**: a primeira matéria ganha imagem larga só com foto própria (`.mini-feature.has-photo`); com a ilustração de editoria, continua pequena ao lado do título.
- **Mais lidas**: numerais grandes vazados (cheios no alto contraste). **Canal de denúncias**: `.wb-photo` com `assets/img/fundo-denuncia.webp`; sem a foto no alto contraste.
- Tokens novos: `--jb-on-photo`, `--jb-on-photo-muted`, `--jb-scrim`; `--jb-on-photo-ink` (05/12/2026: texto do selo preenchido "Vídeo" sobre a foto da manchete — no escuro o `.kind-video` herdava fundo claro e ficava branco sobre branco; agora `.lead-story.has-photo .kind-video` é papel claro com texto escuro nos dois temas).

## Ajustes de 05/12/2026 (Fixes.md) ✅
- **Capa sem buracos**: `.top-main` vira coluna flexível (≥576 px) e o começo do texto da matéria (`.fit-excerpt.is-fill`, linhas calculadas em `home.js`, some se não couberem 2) ocupa a sobra embaixo da chamada grande. O mesmo vale para o **Especial da semana** (05/12/2026): a partir de 992 px, com o Resumo do dia ao lado, `#home-special` vira coluna flexível e o começo do texto da reportagem preenche a altura que sobra embaixo do cartão (abaixo de 992 px as colunas empilham e o texto não aparece). Duplas de editorias (`balancePair`): a coluna mais curta recebe chamadas reais da própria editoria e depois a linha fina (`.mini-sub`, 2 linhas ou `.is-1` com 1) até alcançar a outra; medido por `offsetTop` (ignora a animação de entrada), refeito no `resize` e quando as fontes carregam. `.mini-card:last-child` sem margem/padding (sobravam 28 px antes do divisor).
- **"De outras publicações"**: `.rss-cols` em grade de 2 colunas com 40 px de vão (antes, colunas do Bootstrap com padding: a última borda da coluna esquerda parecia cortada); a última linha de cada coluna fica sem filete; saiu o `<hr>` entre a seção e o canal de denúncias (`.home-wb` com 48 px de margem).
- **Cartões em grade** (`.row > [class*="col"] > .news-card`): `padding`/margem negativa de metade do espaçamento (máx. 14 px) — no repouso continuam alinhados com a grade; no hover a caixa com sombra tem folga em volta do texto.
- **Mensagem no topo**: tokens `--tone-{verde,vermelho,azul,dourado,grafite}-{bg,fg}` com variante escura e de alto contraste (todos ≥ 6,5:1), aplicados por `[data-tone]` (faixa e amostras `.look-tone`).
- **Futebol**: `--fut-text` (nome da competição; claro `#12673A`, escuro `#6CC9A0`, alto contraste `#0B4D2E`/`#8FE0BE`), `.match-group`, `.match-league`; nomes longos com hifenização no card.
- **Cotações**: `.rate-sym` (código da moeda); `.rate-chg` com `position: relative` (o `.visually-hidden` escapava da tabela rolável e esticava `cotacoes.html` em 46 px a 390 px — já acontecia antes).
- **Login/cadastro**: `.auth-tabs` (pílula com marcador que desliza, sem transição com movimento reduzido), `.jb-captcha` com 65 px reservados e texto de carregamento.

## Redesign, entrega 2: temas sazonais (05/12/2026) ✅
Seção 6 do `style.css`: `.deco-garland` substitui `.deco-strip` (removida). Desde 05/12/2026 o cordão de cima fica abaixo do cabeçalho. Detalhes em [[Aparencia-do-Site]]. O cordão corta só na horizontal (`overflow-x: clip; overflow-y: visible`, dentro de `@supports`; sem suporte fica `overflow: hidden`): o brilho das lâmpadas passa da altura de 42 px em vez de terminar numa linha reta (corrigido em 05/12/2026). Os tokens `--deco-*` valem também para `[data-garland]`, então a mesma peça aparece com as cores certas nas prévias do painel. Animação só de `opacity` (barata); parada com movimento reduzido; some no alto contraste e na impressão.

## Redesign, entrega 3: aba Aparência do site (05/12/2026) ✅
Seção 5 (painel), bloco `.look-*`: formulário em blocos e prévia fixa à direita a partir de 1200 px (abaixo, a prévia vem depois do formulário). Cartões de tema com miniatura do topo (`.look-theme-art`, cordão real), escolhido com borda e "✓" desenhado em CSS na cor do cartão (aparece no claro e no escuro). No alto contraste o cordão continua visível só nos cartões (amostra). A `.deco-preview` antiga saiu. Detalhes em [[Aparencia-do-Site]].
