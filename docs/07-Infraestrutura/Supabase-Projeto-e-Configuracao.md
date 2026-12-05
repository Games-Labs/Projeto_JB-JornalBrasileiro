---
tags: [infraestrutura, supabase]
---

# Projeto Supabase e configuração

Código aponta para o projeto cuja URL está em `assets/js/config.js` e `_headers` (`connect-src`). Chaves versionadas são **públicas** (publishable do Supabase, site key do Turnstile, VAPID pública).

## No repositório ✅
SQL em [[Migrations]]; buckets em [[Storage-Buckets]]; extensão `pg_net` criada pelo SQL; segredos do push via Vault (`vault.create_secret`, comandos no `docs/DEPLOY.md`).

## Verificado em 04/12/2026
Ver [[Estado-Real-Supabase]] (migrações, RLS, buckets, Vault, MFA da equipe, advisors).

## No painel do Supabase (❓ ainda não verificável)
- Authentication → Email: confirmação de e-mail (decisão do projeto), política de senha (mín. 8; minúscula, maiúscula, número, símbolo), OTP (validade/tamanho), template **Reset Password com `{{ .Token }}`**.
- SMTP próprio (o padrão só entrega para a equipe do projeto e tem limite baixo).
- URL Configuration: Site URL + Redirect URLs (produção e localhost). Com o **PKCE** (05/12/2026) as mesmas URLs valem (`login.html`, `redefinir-senha.html`, `seguranca.html`); nada muda nos modelos de e-mail.
- Authentication → Providers → Email: **"Secure password change"** (recomendado ligar): troca de senha numa sessão com mais de 24 h pede um código por e-mail (o site já trata, [[Autenticacao-e-MFA]]); modelo **Reauthentication** com `{{ .Token }}` (o padrão já tem). **Não** ligar "exigir a senha atual" no servidor sem teste: a recuperação de senha não tem a senha atual.
- Attack Protection: CAPTCHA Turnstile (secret key).
- Multi-Factor: TOTP com Enroll e Verify ligados.
- Providers: Google (Client ID/Secret; redirect `…/auth/v1/callback`).
- Rate Limits e Advisors (só devem sobrar avisos intencionais de funções `SECURITY DEFINER` chamadas pelo site e a proteção de senhas vazadas, plano Pro).
- Vault: `jb_push_hook_url` e `jb_push_hook_secret` para push.
Ordem recomendada pelo DEPLOY: publicar o site **antes** de ligar o CAPTCHA.

Lista consolidada de variáveis/segredos: [[Segredos-e-Variaveis]].
