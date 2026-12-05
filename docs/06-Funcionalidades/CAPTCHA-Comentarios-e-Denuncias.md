---
tags: [funcionalidade, seguranca, captcha, cloudflare]
estado: parcial (código pronto; exigido só depois dos segredos — ver DEPLOY)
atualizado: 2026-12-04
---

# CAPTCHA (Turnstile) em comentários e denúncias, conferido no servidor

**Antes**: só login/cadastro/recuperação tinham Turnstile (conferido pelo Supabase Auth). Comentários e denúncias dependiam de conta + limites por minuto.
**Agora**:
1. O formulário (`noticia.html` `data-action="comment"`, `denuncias.html` `data-action="report"`) mostra o widget (`JB.Captcha.mount`).
2. Ao enviar, `JB.Captcha.pass(action, widget)` manda o token e o JWT da conta para `POST /api/verify` (`functions/api/verify.js`).
3. A Function confere o token na Cloudflare (`siteverify`, chave **secreta**, `remoteip`, ação igual à do widget) e chama a RPC `captcha_grant(segredo, ação)` **com o token da conta**: o banco libera **um** envio daquela ação por 5 min (`captcha_passes`).
4. O gatilho `captcha_consume` (BEFORE INSERT em `comments` e `reports`) consome a liberação; sem ela, recusa com "captcha". Com a migração 18 (🔲) o passe de **denúncia** é apagado ao ser usado (anonimato: não sobra conta + hora); o de comentário continua marcado `used_at`.

**Ligar** ([[Segredos-e-Variaveis]], `docs/DEPLOY.md`): `TURNSTILE_SECRET` e `CAPTCHA_HOOK_SECRET` no Cloudflare **e** o mesmo valor de `CAPTCHA_HOOK_SECRET` no Vault como `jb_captcha_hook_secret`. Enquanto o segredo do Vault não existe, `captcha_required()` é falso e o banco não exige (a Function responde `skipped`). Cadastre os dois lados juntos: Vault sem Cloudflare = comentários/denúncias recusados (a aba Segurança mostra em vermelho).
**Sem Function** (servidor estático, `file://`): `/api/verify` 404/405/501 → o navegador segue e o banco decide.
**Newsletter**: ainda sem CAPTCHA no servidor ([[Pendencias-e-Debitos-Tecnicos]]).
