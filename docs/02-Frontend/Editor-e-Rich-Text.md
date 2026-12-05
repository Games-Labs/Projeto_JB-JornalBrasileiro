---
tags: [frontend, editor, conteudo]
---

# Editor de matérias e texto rico

Arquivo: `assets/js/editor.js` (1070 l.) + `pages/editor.html[?id=][&divisao=educa]`. É o **único lugar onde matérias são escritas**. Funcionalidade completa em [[Texto-Rico-Midia-e-Graficos]] e [[Fluxo-Editorial]].

## Como funciona ✅
- Corpo = `contenteditable` (`rte`) com `document.execCommand` (`styleWithCSS=false`, separador `p`). `domToBlocks(root)` (`walk`) serializa o DOM de volta para o formato de blocos (array de strings) de `news.body`.
- **Colar**: passa pelo mesmo serializador (`DOMParser` + `domToBlocks`); HTML colado **nunca** é inserido direto.
- Painéis: imagem no meio do texto (`![legenda](src)`), fórmula (`$$`), exercício (`?? … => …`), links (`addLink`), vídeo, gráfico (linha-a-linha `parseChartLine`), fontes, personagens, cronologia, atualizações ao vivo, correções.
- Créditos: coautores (`news.coauthors`), "Edição:" (`news.edit_credits`; **bug corrigido em 05/12/2026**: o botão "Adicionar" não fazia nada porque `nameLimit(lista, valor)` era passado direto como `check(valor, lista)` e estourava com `list.join is not a function`; agora `check: (v, list) => nameLimit(list, v)` — testado adicionar, Enter, duplicado, remover, salvar, recarregar e a linha "Edição:" na matéria), colaboradores de edição (`news.editors`, `renderCollab`), tags (`chipField`) e selos de matéria (`renderBadgePicks`).
- Imagem de capa: `resize` no canvas → WebP 0,82 (JPEG se o navegador não gerar WebP) → `JB.Media.upload` (Storage). Ver [[Storage-Buckets]].
- **Rascunhos locais** `JB.Drafts` (`jb_drafts`, máx. 10, apagado ao salvar): `Drafts.set(draftKey(), formState())` quando há alterações; `offerDraft` oferece restaurar; `beforeunload` avisa sair sem salvar.
- `recheck` a cada 60 s (e ao focar): se o cargo mudou, perde o acesso.
- Divisão: `?divisao=educa` (professor sempre) → `syncDivision` ajusta categorias/tipos.
- Validação em `validate()`; prévia do card (`renderCard`); contagem e tempo de leitura (`counts`, `renderStats`).

## Formato do corpo (resumo)
Cada elemento do array é um bloco: `## ` h2, `### ` h3, `> ` citação, `- `/`1. ` itens, `![cap](src)` imagem, `$$ tex` fórmula em bloco, `?? pergunta\n=> resposta` exercício, senão parágrafo. Inline: `**negrito**`, `*itálico*`, `[txt](https://url)`, `$$tex$$`, `\n` = quebra, escapes com barra. Entrevistas: linhas `P:`/`R:`. Renderização **só** via `util.bodyHTML`/`util.inlineHTML` (escapa antes; links só http/https). `util.plainText` para busca/tempo de leitura. TeX é salvo com barras duplicadas (`unescTex`).

## Riscos / pontos de atenção
- `execCommand` é API obsoleta (🟡 débito técnico, ver [[Pendencias-e-Debitos-Tecnicos]]).
- Em SQL que insere corpos com `$$`, usar dollar-quote nomeado (`do $educa$`), nunca `$$`.
- Imagem inserida no meio do texto e depois removida continua no bucket (README admite).
