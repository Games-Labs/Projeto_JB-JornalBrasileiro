---
tags: [funcionalidade, auth]
estado: implementado
---

# Cadastro e login

Páginas `cadastro.html`, `login.html` (`auth.js`). Campos do cadastro: nome, e-mail, senha (regras `passwordIssues`), data de nascimento (≥16, validada no cliente e no banco), CAPTCHA. Login: e-mail+senha ou Google; backoff de erro; `proceed(user)` redireciona (`?next=`). Equipe sem MFA/idade é levada a `seguranca.html`. Detalhes de segurança: [[Autenticacao-e-MFA]]. Ver também [[Recuperacao-de-Senha]].
Dependência externa: confirmação de e-mail e SMTP no painel do Supabase (README sugere desligar "Confirm email" para fins acadêmicos — ❓ estado real).
