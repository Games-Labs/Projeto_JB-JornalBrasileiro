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
Ver [[Texto-Rico-Midia-e-Graficos]] (fórmulas) e [[Papeis-e-Permissoes]].

**Visibilidade (04/12/2026)**: o administrador pode ocultar o JB Educa do público na aba Aparência ([[Aparencia-do-Site]]): links somem e `educa.html` mostra aviso; a equipe continua vendo. É só interface (os dados seguem no banco).
