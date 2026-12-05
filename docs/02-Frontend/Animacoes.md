---
tags: [frontend, animacao]
---

# Animações

Arquivos: `assets/css/motion.css` (tokens `--jb-motion-*`, por divisão em `:root[data-division]`) e `assets/js/motion.js` (149 l.; funções `show`, `onIntersect`, `prepare`, `scan`, `revealAll`, `pop`). Sem GSAP/biblioteca.

- **Reveal**: blocos que casam com a lista `REVEAL` ou `[data-reveal]` entram uma vez (IntersectionObserver + MutationObserver, chave evita reanimar em re-render). Nada fica escondido sem JS, com movimento reduzido ou em `data-page="admin"`.
- `.jb-pop` (retorno em seguir/favoritar), `.jb-bump` (contador do sino), barra de leitura `.jb-progress` (página `noticia`, `.article-body`).
- Reduzir movimento: `prefers-reduced-motion` ou `A11y.motion` → `html[data-motion="reduce"]`. Chrome headless reporta movimento reduzido: testar com `--force-prefers-no-reduced-motion`.
- Estado: ✅ implementado. Testes: só descritos no README ([[Situacao-dos-Testes]]).

**05/12/2026**: as transições curtas do `style.css` (botões, menus, cartões, cabeçalho) usam `var(--jb-motion-fast, .18s)` em vez de `.15s`/`.18s`/`.2s` soltos; o valor de reserva mantém o efeito se o `motion.css` faltar.

**05/12/2026 (temas sazonais)**: o cordão decorativo anima só `opacity` (`@keyframes jb-bulb`) nas lâmpadas do Natal e nas estrelas do Ano-novo, com durações e atrasos diferentes por peça; parado com `prefers-reduced-motion` e com `data-motion="reduce"`.
