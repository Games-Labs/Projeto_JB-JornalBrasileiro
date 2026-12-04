---
tags: [funcionalidade, conteudo]
estado: implementado
---

# Texto rico, vídeo, gráficos e matemática

**Texto**: formato de blocos descrito em [[Editor-e-Rich-Text]]; renderização única em `util.bodyHTML/inlineHTML/blockOf` (`storage.js`, escapa antes; links só http/https; parágrafos legados continuam válidos). Imagens no corpo: `![legenda](src)` → `<figure class="body-figure" data-src>`.

**Vídeo** (`news.video`): ID de 11 caracteres ou `channel:UC…` (live do canal). `util.parseVideo` normaliza links; `news_video_format` valida no banco. `util.videoHTML` mostra *facade* com miniatura de `i.ytimg.com` (só com consentimento `external`; canal usa a imagem da matéria) e `layout.js` troca por iframe `youtube-nocookie.com` ao clicar (CSP `frame-src`). Versionado.

**Gráficos** (`chart.type` ∈ `JB.CHART_TYPES`: bar, column, line, area, donut): `util.chartHTML` (SVG/HTML; sempre valores escritos + tabela equivalente); `barChartHTML` força barras (audiência no admin).

**Matemática/exercícios** (Educa): bloco `$$ tex`, inline `$$tex$$`, `?? pergunta\n=> resposta`; `util.texToMathML` converte um subconjunto de LaTeX para MathML (`GREEK` e parser em `storage.js`). SQL que insere esses corpos dentro de `do` deve usar tag nomeada (`do $educa$`).

**Riscos**: o conversor TeX é próprio (subconjunto); fórmulas fora do subconjunto não renderizam como esperado (❓ sem testes versionados).
