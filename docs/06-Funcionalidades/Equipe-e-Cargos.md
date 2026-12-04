---
tags: [funcionalidade, admin]
estado: implementado
---

# Equipe e cargos

`admin-equipe.html` (`initTeam`, editor): mostra equipe e quem tem selo; busca qualquer conta (`list_members`, com e-mail); define cargo (`set_member_role`), remove da equipe e dá selos; histórico de mudanças (`role_changes`, `Members.loadLog`). Regras no banco: [[Papeis-e-Permissoes]]. Página pública da equipe: `autor.html` (`Members.loadStaff()` sob demanda, `staff_profiles`).
Co-autoria e colaboração: `news.coauthors` (assinatura, `util.bylineNames/bylineHTML`), `news.edit_credits` ("Edição:", **não** é permissão) e `news.editors` (permite editar; só criador/editor altera). Nomes comparados sem caixa (`util.sameName`).
**Risco**: referência a autores por nome (sem FK).
