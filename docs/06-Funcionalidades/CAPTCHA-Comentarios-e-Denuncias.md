---
tags: [funcionalidade, seguranca, captcha, cloudflare]
estado: funcionando (exigido; conferido em 06/12/2026)
atualizado: 2026-12-05
---

# CAPTCHA (Turnstile) em comentários e denúncias, conferido no servidor

**Antes**: só login/cadastro/recuperação tinham Turnstile (conferido pelo Supabase Auth). Comentários e denúncias dependiam de conta + limites por minuto.
**Agora**:
1. O formulário (`noticia.html` `data-action="comment"`, `denuncias.html` `data-action="report"`) mostra o widget (`JB.Captcha.mount`).
2. Ao enviar, `JB.Captcha.pass(action, widget)` manda o token e o JWT da conta para `POST /api/verify` (`functions/api/verify.js`).
3. A Function confere o token na Cloudflare (`siteverify`, chave **secreta**, `remoteip`, ação igual à do widget) e chama a RPC `captcha_grant(segredo, ação)` **com o token da conta**: o banco libera **um** envio daquela ação por 5 min (`captcha_passes`).
4. O gatilho `captcha_consume` (BEFORE INSERT em `comments` e `reports`) consome a liberação; sem ela, recusa com "captcha". Com a migração 18 (✅ aplicada em 05/12/2026) o passe de **denúncia** é apagado ao ser usado (anonimato: não sobra conta + hora); o de comentário continua marcado `used_at`.

**Ligar** ([[Segredos-e-Variaveis]], `docs/DEPLOY.md`): `TURNSTILE_SECRET` e `CAPTCHA_HOOK_SECRET` no Cloudflare **e** o mesmo valor de `CAPTCHA_HOOK_SECRET` no Vault como `jb_captcha_hook_secret`. Enquanto o segredo do Vault não existe, `captcha_required()` é falso e o banco não exige (a Function responde `skipped`). Cadastre os dois lados juntos: Vault sem Cloudflare = comentários/denúncias recusados (a aba Segurança mostra em vermelho).
**Segredos diferentes** (visto em 05-06/12/2026: Vault com 45 caracteres, 2 especiais; nenhum passe concedido, todo `captcha_grant` com `sem permissão`): o Turnstile passa, mas o banco recusa a liberação, e todo comentário/denúncia falha. No código (06/12/2026, **ainda sem commit/deploy**) a Function passa a responder `error: 'config'` (500) e registra `JB captcha: CAPTCHA_HOOK_SECRET diferente…`; o leitor vê "problema de configuração", não "robô". A aba Segurança **não** detecta esse caso (o `GET /api/verify` só diz se as variáveis existem). Correção: mesmo valor nos dois lados (DEPLOY, passo 7) e publicar de novo. **Resolvido em 06/12/2026**: segredo novo (43 caracteres base64url) no Vault e no Cloudflare + redeploy; o primeiro comentário real passou (passe concedido e usado às 02:03 UTC). O endereço `xxxx.jornalbrasileiro.pages.dev` é um deploy fixo: teste no endereço principal.
**Sem Function** (servidor estático, `file://`): `/api/verify` 404/405/501 → o navegador segue e o banco decide.
**Newsletter**: ainda sem CAPTCHA no servidor ([[Pendencias-e-Debitos-Tecnicos]]).
