---
tags: [funcionalidade, seguranca, mfa]
estado: implementado no código; migração 17 🔲 não aplicada (ensaiada); depende do template de e-mail com {{ .Token }}; fluxo completo não testado com conta real
atualizado: 2026-12-05
---

# Recuperação da conta sem o app autenticador

Duas saídas para quem perdeu o celular com o app autenticador, as duas em `seguranca.html`, na tela do código ("Perdeu o aparelho?").

## 1. Códigos de recuperação (migração 17) — preferida
- **Gerar**: em "Verificação em duas etapas", conta com app ativo e sessão **aal2** gera **10 códigos** `xxxxx-xxxxx` (alfabeto de 32 símbolos sem 0/o/i/l, 50 bits cada; `mfa_codes_generate`). Aparecem **uma vez** (copiar, baixar `.txt`, "Já guardei"); gerar de novo invalida os anteriores (pede confirmação). Até 5 gerações por dia.
- **Guardados só como hash bcrypt** (`mfa_recovery_codes.code_hash`, `crypt(..., gen_salt('bf', 10))`); a tabela não tem grant para ninguém da API, só as funções leem. Nem a redação vê os códigos; o painel mostra só **quantos** valem (`admin_user_detail.mfa_codes`).
- **Usar** (`mfa_recovery_use_code`): depois do login com senha (sessão aal1), "Usar um código de recuperação". Código certo (maiúsculas/hífen ignorados): **todos** os códigos e fatores TOTP são apagados, as outras sessões encerradas, pedidos de recuperação pendentes cancelados. Errado: `account.mfa.code_failed`; **5 erros em 1 hora bloqueiam** (e o dono é avisado no 5º).
- Os códigos valem só se foram gerados **depois** do app ativo atual (`mfa_codes_left`): trocar o app torna os antigos inválidos (a tela pede para gerar novos). Remover o último app (`mfa.disabled`) apaga os códigos.

## 2. Pelo e-mail + senha, com espera de 24 h (migrações 12 e 17)
1. Código por e-mail (`Auth.sendEmailCode` → `signInWithOtp`, `shouldCreateUser: false`, com CAPTCHA) e digita (`Auth.verifyEmailCode` → `verifyOtp type 'email'`). O link do e-mail também funciona (`seguranca.html?recuperar=1`).
2. **Confirma a senha da conta** e registra o pedido (`mfa_recovery_request(p_password)`): o banco confere a senha com o hash do Supabase Auth (`auth.users.encrypted_password`, bcrypt). Senha errada: `account.mfa.recovery_password_failed`; 5 erros em 1 hora bloqueiam. Conta **sem senha** (só Google) ou com hash que não seja bcrypt: recusado, use um código ou fale com a administração.
3. **Recusado se a conta ainda tem códigos de recuperação válidos** (use um deles).
4. **Equipe** (professor, jornalista, coordenador, admin): o pedido nasce com `needs_approval` e **um administrador precisa aprovar** em Contas e banimentos (detalhe da conta → Aprovar/Recusar; `mfa_recovery_decide`, só admin, nunca o próprio pedido). A tela orienta a confirmar com a pessoa por outro canal. Recusar cancela o pedido e avisa a pessoa.
5. Depois das 24 h (e da aprovação, se equipe), pede um código novo e conclui (`mfa_recovery_complete`): fatores e códigos apagados, outras sessões encerradas.

**Proteções que continuam**: e-mail confirmado **nos últimos 15 min** (`email_proof_recent()`: `amr` com `otp`/`magiclink`); no máximo 3 pedidos em 30 dias; **entrar com o código do app cancela** o pedido pendente; o dono cancela pelo botão "Cancelar o pedido".

**Auditoria** (`audit_log`, rótulos no painel): `account.mfa.codes_generated`, `account.mfa.code_failed`, `account.mfa.recovered_code`, `account.mfa.recovery_requested` (com `needs_approval`), `account.mfa.recovery_password_failed`, `account.mfa.recovery_approved`, `account.mfa.recovery_rejected`, `account.mfa.recovery_cancelled`, `account.mfa.recovered` (com quem aprovou).
**Notificações** (sino + push): códigos gerados, código usado, 5 erros de código, pedido registrado, aprovado/recusado, concluído; administradores recebem pedido de equipe aguardando aprovação e MFA de equipe removido (por código ou e-mail).

**Tabelas**: `mfa_recoveries` (+ `needs_approval`, `approved_at`, `approved_by`, `approved_by_name`) e `mfa_recovery_codes` — RLS sem grants; só funções `security definer`.
**Código**: `supabase-backend.js` (`Auth.mfaCodesStatus/mfaCodesGenerate/mfaUseCode`, `mfaRecoveryRequest(password)` com recuo para o banco sem a 17, `mfaRecoveryStatus` com `needsApproval/approvedAt`, `JB.Moderation.decideRecovery`), `seguranca.js` + `pages/seguranca.html` (`#usecode-form`, `#codes-box`, `#recovery-request-form`), `admin.js` (detalhe da conta).
**Configuração necessária** ([[Segredos-e-Variaveis]], `docs/DEPLOY.md`): template **Magic Link** do Supabase com `{{ .Token }}` e `seguranca.html` nas Redirect URLs. ❓ estado no painel do Supabase.
**Testes**: ensaio da 17 em transação desfeita no projeto real (geração, hash bcrypt, sem texto puro guardado, aal1 não gera, código errado/certo/maiúsculas, bloqueio na 6ª tentativa, e-mail recusado com códigos válidos, senha errada, aprovação exigida para jornalista, não-admin não decide, admin aprova, conclusão, leitor sem aprovação, sem prova de e-mail recusado). Interface testada no navegador com a conta simulada ([[Situacao-dos-Testes]]).
**Riscos restantes**: quem tem **e-mail e senha** de um **leitor** sem códigos remove o MFA se o dono não reagir em 24 h (o aviso sai no sino/push, não por e-mail). Para a equipe isso exige também a aprovação de um admin. Perder os códigos **e** o acesso ao e-mail = só a administração (SQL/painel do Supabase). Ver [[Vulnerabilidades-e-Riscos]] #15.
