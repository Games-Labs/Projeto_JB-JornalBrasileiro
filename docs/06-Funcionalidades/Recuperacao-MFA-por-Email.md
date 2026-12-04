---
tags: [funcionalidade, seguranca, mfa]
estado: implementado (depende do template de e-mail com {{ .Token }}; fluxo completo não testado com conta real)
atualizado: 2026-12-04
---

# Recuperação da conta sem o app autenticador

**Faz**: quem perdeu o celular com o app autenticador recupera o acesso **pelo e-mail**, sem depender de um administrador. Na tela do código (`seguranca.html`, "Perdeu o aparelho? Recuperar o acesso pelo e-mail"):
1. Recebe um código por e-mail (`Auth.sendEmailCode` → `signInWithOtp`, `shouldCreateUser: false`, com CAPTCHA) e digita (`Auth.verifyEmailCode` → `verifyOtp type 'email'`). O link do e-mail também funciona (`seguranca.html?recuperar=1`).
2. Registra o pedido (`mfa_recovery_request`): começa uma **espera de 24 h**; a pessoa recebe aviso no sino/push em todos os aparelhos; administradores são avisados quando é alguém da equipe.
3. Depois das 24 h, pede um código novo e conclui (`mfa_recovery_complete`): os fatores TOTP são apagados e as **outras sessões** encerradas. Equipe precisa ativar um app novo para voltar ao painel.

**Proteções (no banco)**: o e-mail precisa ter sido confirmado **nos últimos 15 min** (`email_proof_recent()`: `amr` do JWT com `otp`/`magiclink`); no máximo 3 pedidos em 30 dias; **entrar com o código do app cancela** o pedido pendente (`log_account_event('mfa.verified')` em aal2), assim quem roubou só a senha e o e-mail é barrado se o dono ainda tem o app; o dono também cancela pelo botão "Cancelar o pedido". Auditoria: `account.mfa.recovery_requested`, `account.mfa.recovery_cancelled`, `account.mfa.recovered`.
**Tabela**: `mfa_recoveries` (RLS sem grants; só funções). Status no painel: detalhe da conta em [[Moderacao-de-Contas]] e contador na aba Segurança.
**Configuração necessária** ([[Segredos-e-Variaveis]], `docs/DEPLOY.md`): template **Magic Link** do Supabase com `{{ .Token }}` e `seguranca.html` nas Redirect URLs. ❓ estado no painel do Supabase.
**Riscos**: quem controla o e-mail **e** a senha, e o dono não reage em 24 h, consegue remover o MFA (troca consciente de segurança por recuperabilidade). Códigos de recuperação offline continuam pendentes ([[Pendencias-e-Debitos-Tecnicos]]).
