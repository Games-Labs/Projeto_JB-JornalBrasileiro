---
tags: [funcionalidade, auth]
estado: parcial (depende de SMTP/template)
---

# Recuperação de senha

Fluxo: `recuperar-senha.html` → `Auth.requestPasswordReset` (`resetPasswordForEmail`; resposta **sempre neutra**) → e-mail com **código** e **link**.
- **Código**: `#code-form` na mesma página → `Auth.verifyRecoveryCode` (`verifyOtp` tipo `recovery`; qualquer recusa = mesma mensagem; não reverifica se só a senha foi recusada). Não depende de Redirect URLs.
- **Link**: `redefinir-senha.html` (fluxo implícito; `_headers`: `no-referrer`, `no-store`).
- Só uma sessão `PASSWORD_RECOVERY` marcada em `sessionStorage` (`jb_recovery`; sem senha/token) pode definir senha → `updateUser` → logout global. Conta com MFA precisa de aal2 (`updatePassword(next, mfaCode)`).
- `sw.js` nunca guarda URLs com `code`, `token`, etc. (`SENSITIVE`).
**Config externa obrigatória (❓ não verificável)**: SMTP próprio, Redirect URLs, template "Reset Password" com `{{ .Token }}`. Sem isso leitores comuns não recebem e-mails ([[Supabase-Projeto-e-Configuracao]]). README: entrega real do e-mail **nunca foi testada automaticamente**.
