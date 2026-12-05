---
tags: [funcionalidade, educa]
estado: implementado
---

# JB Educa

**Faz**: segunda divisão (`news.division='educa'`) com aulas e listas de exercícios por disciplina (Matemática, Português, Redação, Ciências, História, Geografia, Inglês), fórmulas, exercícios com resposta escondida e calculadora de Bhaskara. ✅

**Como**: `pages/educa.html` (`data-division="educa"`) + `educa.js` (calculadora `solve`, filtros `?materia=` e tipo); `JB.DIVISIONS` define categorias/tipos/tagline/`themeColor`; `JB.ui.setDivision` aplica tokens `--educa*` verdes e `html[data-division]`. `News.all()` = só `jb`; `News.published()` = todas; `News.byDivision(d)`. Cargo `professor` escreve só Educa (`Auth.divisions()`); editor com `?divisao=educa`.
**Banco**: tabela `divisions` (+ FK `news.division`), checks de `category`/`kind` ampliados (11). Nova divisão = linha em `divisions` + entrada em `JB.DIVISIONS`.
**RSS** inclui o Educa (prefixo "JB Educa:"); sitemap lista `pages/educa`.
**Estado real (04/12/2026)**: 0 matérias `educa` e 0 tags no banco publicado — a divisão está vazia em produção ([[Estado-Real-Supabase]]).
**Professor restrito ao Educa no banco (migração 16, ✅ aplicada em 05/12/2026)**: além de escrever só no Educa, o professor passa a **ler** só as publicadas e o que é da divisão `educa` (rascunhos, agendadas e versões do jornal somem para ele), não vê a audiência do site e, no lockdown, continua só com os materiais do Educa. Espelho na interface: `Auth.isNewsroom()`, `News.everything()` local, menu "Audiência e visitas" só para a redação, aviso de lockdown próprio ([[Papeis-e-Permissoes]]).
Ver [[Texto-Rico-Midia-e-Graficos]] (fórmulas) e [[Papeis-e-Permissoes]].

**Visibilidade (04/12/2026)**: o administrador pode ocultar o JB Educa do público na aba Aparência ([[Aparencia-do-Site]]): links somem e `educa.html` mostra aviso; a equipe continua vendo. É só interface (os dados seguem no banco). **Corrigido em 05/12/2026**: com o Educa oculto, `layout.js` troca o conteúdo pelo aviso e `educa.js` estourava `TypeError … addEventListener` no console (procurava a grade que não existe mais); agora para antes. Visto na varredura de console com o banco publicado (que está com o Educa oculto ou em bloqueio); já acontecia no commit anterior.
