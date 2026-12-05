---
tags: [seguranca, auth]
---

# Autenticação, idade mínima e MFA

Arquivos: `assets/js/auth.js` (login/cadastro/recuperação), `seguranca.js` + `pages/seguranca.html` (idade e MFA), `supabase-backend.js` (`Auth.*`), `storage.js` (versão local simulada e espelhos `Auth.role/realRole/accountOk`), SQL `my_role`, `check_signup_age`, `confirm_age` ([[Funcoes-e-Triggers]]).

## Contas ✅
- **Supabase Auth**: e-mail+senha e **Google** (botão só aparece se o provedor está ligado: `Auth.googleAvailable`). Perfil criado por trigger com role `leitor`.
- **Senha**: `PASSWORD_MIN`=8 + minúscula, maiúscula, número, símbolo (`util.passwordIssues`); mesma política configurada no painel do Supabase (quem impõe é o Supabase). Proteção contra senhas vazadas: só plano Pro ([[Supabase-Projeto-e-Configuracao]]).
- **CAPTCHA** Cloudflare Turnstile (`JB.Captcha.mount`, chave pública em `config.js`): login, cadastro, recuperação e troca de senha; token conferido pelo Supabase. No modo local é no-op.
- **Backoff de senha errada** (`auth.js`, sessionStorage `jb_login_guard`): após 5 erros seguidos nesta aba espera 30 s, 1 min, 2 min… até 15 min. É só proteção de UX no cliente (limpar a aba zera); o limite real é do Supabase (rate limits).
- **Idade ≥16**: cadastro envia `birth_date` nos metadados; trigger `check_signup_age` valida e **descarta** a data (guarda só `age_verified_at`). Google/sem data: `confirm_age(date)` na página de segurança; menor de 16 → conta apagada. A data é **autodeclarada** (sem verificação independente).
- **Exclusão da própria conta**: `delete_my_account()` (aal2 se tem MFA).

## `my_role()` e conta "liberada"
Só devolve cargo se idade confirmada **e** (sessão `aal2` **ou** leitor sem MFA). Logo **equipe sem MFA não tem poder nenhum** (RLS e funções). Espelho JS: `Auth.realRole()` (perfil) vs `Auth.role()` (efetivo, `null` até `Auth.accountOk()`); `Auth.mfaState()` = `ok | challenge | enroll`.

## MFA (TOTP) ✅
`seguranca.js`: `mfaEnroll` (QR), `mfaVerify`, `mfaRemove`, `mfaFactors`. Obrigatório para admin/coordenador/jornalista/professor (na prática, pelo `my_role`); opcional para leitores, mas depois de ativado o código é pedido em todo login. `layout.js` redireciona para `seguranca.html` enquanto `mfaState()==='challenge'` (`?next=`). Trocar/recuperar senha de conta com MFA exige aal2 (`updatePassword(next, mfaCode)`, `changePassword(cur, next, captcha, mfaCode)`). Perder o celular: **códigos de recuperação** de uso único (migração 17, hash bcrypt) ou **recuperação pelo e-mail + senha** com espera de 24 h e, para a equipe, aprovação de um admin ([[Recuperacao-MFA-por-Email]], migrações 12 e 17); em último caso, remover o fator no painel Supabase (Authentication → Users).

## Eventos de auditoria de conta
`log_account_event('login' | 'mfa.enabled' | 'mfa.disabled' | 'mfa.verified' | 'password.changed')`, limitado a 30 eventos por 10 min por conta. Desde a migração 12, `mfa.verified` em aal2 cancela um pedido pendente de recuperação do MFA. Ver [[Lockdown-e-Auditoria]].

## Modo local
Login **simulado** (hash fraco), admin demo semeado **só no modo local**, nada de credenciais na UI. Nunca apresentar como segurança real ([[Modos-de-Execucao]]).

## Riscos / lacunas
- ❓ Configurações do painel Supabase (SMTP, Redirect URLs, template com `{{ .Token }}`, Turnstile secret, MFA TOTP, Google) não são verificáveis pelo repositório. Ver [[Duvidas-Nao-Verificadas]].
- Códigos de recuperação do MFA: migração 17 (✅ aplicada em 05/12/2026); a recuperação pelo e-mail passou a pedir a senha e, para a equipe, a aprovação de um administrador.
- Sessões: a pessoa vê e encerra as próprias em `seguranca.html` ([[Sessoes-e-Dispositivos]]); `my_role()` exige sessão viva.

## PKCE e reautenticação (05/12/2026)
- **PKCE**: `createClient(..., { auth: { flowType: 'pkce' } })` em `supabase-backend.js`. Links de e-mail (confirmação, recuperação de senha, link mágico da recuperação do MFA) e o Google voltam com `?code=`; o supabase-js troca pelo token com o *code verifier* guardado em `localStorage` (`sb-<ref>-auth-token-code-verifier` e, desde a 2.120.0, um por pedido: `…-flow-<id>-code-verifier`, com `?sb_flow_id=` no link). Tokens nunca passam pela URL. Fluxos que continuam iguais: e-mail+senha, códigos numéricos (`verifyOtp`, funcionam em qualquer aparelho), MFA. Link aberto em outro navegador: o e-mail é confirmado, mas a sessão não abre (mensagens em `login.html` e `redefinir-senha.html`). Detalhe da recuperação: [[Recuperacao-de-Senha]]. Os modelos de e-mail usam `{{ .ConfirmationURL }}` e `{{ .Token }}`: nada muda neles.
- **Reautenticação na troca de senha**: `changePassword` já confere a senha atual (login novo com CAPTCHA, que abre sessão nova) e o código do app. Se o painel do Supabase tiver **"Secure password change"** ligado e o servidor responder `reauthentication_needed`, o site chama `reauthenticate()` (código por e-mail) e mostra o campo "Código do e-mail" em `perfil.html` (`updateUser({ password, nonce })`). Como a sessão é sempre nova, na prática o pedido de código quase não aparece. Configuração no painel: [[Supabase-Projeto-e-Configuracao]].
- **supabase-js**: 2.120.0 desde 05/12/2026 (cópia da 2.45.4 guardada para voltar); detalhes em [[Supabase-JS-Versao]].
