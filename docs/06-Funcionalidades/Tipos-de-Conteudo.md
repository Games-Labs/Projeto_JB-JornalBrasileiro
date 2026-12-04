---
tags: [funcionalidade, editorial]
estado: implementado
---

# Tipos de conteúdo e seções

**Tipos** (`JB.KINDS`, `news.kind`): noticia, reportagem, analise, opiniao, editorial, entrevista, checagem, aovivo (+ `aula`, `exercicios` no Educa). ✅
- **Ao vivo**: `live=true` + `updates[]`; `ao-vivo.html` e a capa atualizam a cada 30 s (`article.js` chama `News.refresh(id)` por `setInterval` 30000).
- **Checagem**: `verdict` ∈ `verdadeiro|impreciso|fora_de_contexto|falso` (`JB.VERDICTS`), filtro em `verificacao.html`.
- **Investigação**: `timeline[]`, `people[]`, `sources[]`, `chart` (Central de Investigações).
- **Entrevista**: linhas `P:`/`R:` no corpo.
- **Opinião/análise/editorial**: `OPINION_KINDS`, página `opiniao.html` com colunistas (`authors.columnist`).

**Arquivos**: `news-list.js` (`data-kind`, `data-filter`), `article.js` (`liveHTML`, `timelineHTML`, `sourcesHTML`, `correctionsHTML`, `verdictBox`, `kindNote`), `storage.js` (`sectionSamples`, `util.verdictBadge/liveBadge`), SQL `05_secoes_editoriais.sql`. Links de `sources` passam por `util.safeUrl` (http/https).
**Amostras**: `sectionSamples()` em `storage.js` ↔ `supabase/06_exemplos_secoes.sql` (gerado; manter em sincronia).
