---
tags: [funcionalidade, auth]
estado: parcial (depende de SMTP/template)
---

# Recuperação de senha

Fluxo: `recuperar-senha.html` → `Auth.requestPasswordReset` (`resetPasswordForEmail`; resposta **sempre neutra**) → e-mail com **código** e **link**.
- **Código**: `#code-form` na mesma página → `Auth.verifyRecoveryCode` (`verifyOtp` tipo `recovery`; qualquer recusa = mesma mensagem; não reverifica se só a senha foi recusada). Não depende de Redirect URLs.
- **Link**: `redefinir-senha.html` (`_headers`: `no-referrer`, `no-store`). Desde 05/12/2026 o cliente usa **PKCE** (`flowType: 'pkce'`): o link volta com `?code=` e a sessão só abre no **mesmo navegador** em que a recuperação foi pedida (o supabase-js guardou o *code verifier*). A 2.120.0 avisa `PASSWORD_RECOVERY` (a 2.45.4 avisava `SIGNED_IN`); além do evento, `recoveryState()` reconhece a sessão de recuperação pelo verifier lido antes da troca (termina em `/recovery`; na 2.45.4, `/PASSWORD_RECOVERY`; o do pedido vem pelo `?sb_flow_id=`). Link aberto em outro navegador: tela "Abra o link no mesmo navegador" (ou use o código numérico). Links do fluxo antigo (com `#access_token`) enviados antes do deploy deixam de funcionar: peça outro.
- Só uma sessão `PASSWORD_RECOVERY` marcada em `sessionStorage` (`jb_recovery`; sem senha/token) pode definir senha → `updateUser` → logout global. Conta com MFA precisa de aal2 (`updatePassword(next, mfaCode)`).
- `sw.js` nunca guarda URLs com `code`, `token`, etc. (`SENSITIVE`).
**Config externa obrigatória (❓ não verificável)**: SMTP próprio, Redirect URLs, template "Reset Password" com `{{ .Token }}`. Sem isso leitores comuns não recebem e-mails ([[Supabase-Projeto-e-Configuracao]]). README: entrega real do e-mail **nunca foi testada automaticamente**.
