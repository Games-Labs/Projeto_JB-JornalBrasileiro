---
tags: [frontend, css, acessibilidade]
---

# CSS, temas e acessibilidade

Arquivos: `assets/css/style.css` (1290 l.), `assets/css/motion.css` (135 l.). Ordem: Bootstrap → style → motion. Sobrescrever variáveis do Bootstrap em vez de lutar com especificidade. **Sem reset global** e sem mudar a ordem de carga (já quebrou o layout).

## Tokens ✅ (documentados no CSS e no CLAUDE.md)
`--jb-accent` #941F2B, `--jb-ink`, `--jb-paper`, `--jb-card`, `--jb-muted`, `--jb-rule`, `--jb-accent-fill` (fundos com texto branco); cores de editoria `--cat-*` (classe `cat-<categoria>`, `util.catTag`); Esportes usa `--cat-esportes-text` (o laranja da marca reprova em 4,5:1). Usar tokens, não hex. Toda cor nova precisa de variante **escura** e de **alto contraste**.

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
