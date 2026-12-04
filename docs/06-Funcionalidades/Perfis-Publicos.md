---
tags: [funcionalidade, perfil]
estado: implementado
---

# Perfis

- **Perfil próprio** (`perfil.html`, `perfil.js`, `noindex`): nome, bio, cidade, interesses, avatar (canvas → JPEG 256 px, data URL ≤300 KB), troca de senha, MFA (link), exclusão da conta.
- **Perfil público** (`perfil-publico.html?id=`): via RPC `public_profile` — nome, avatar, bio, cargo, selos, data de entrada; **nunca** e-mail/cidade/interesses. Equipe leva o selo do JB; mostra matérias publicadas; comentários do usuário.
- Em lockdown só a equipe enxerga perfis.
Links: `util.profileUrl(id)`.
