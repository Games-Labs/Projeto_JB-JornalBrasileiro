---
tags: [infraestrutura, seguranca]
---

# Segredos e variáveis (sem valores)

Modelo: `exemplosecret.env` → copiar para `.env` (ignorado). **Nenhum valor real vai para o repositório ou para estas notas.**

| Nome | Onde cadastrar | Pública? | Uso |
|---|---|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Cloudflare (opcional) | sim | Functions; padrão = valores de `config.js` |
| `THESPORTSDB_KEY` | Cloudflare (Secret, opcional) | não | futebol (sem ela usa chave pública de teste) |
| `AWESOMEAPI_KEY` | Cloudflare (Secret, recomendada) | não | cotações em tempo real (sem ela a AwesomeAPI recusa os IPs do Cloudflare e vale a reserva diária) |
| `VAPID_PRIVATE_KEY` | Cloudflare **Secret** | **não** | assinar push |
| `VAPID_PUBLIC_KEY` | `config.js` (e Cloudflare se trocar o par) | sim | inscrição/assinatura |
| `PUSH_HOOK_SECRET` | Cloudflare **Secret** + Vault `jb_push_hook_secret` | **não** | autoriza o banco a chamar `/api/push` |
| `jb_push_hook_url` | Vault do Supabase | não | endereço de `/api/push` (precisa ser `https://SITE/api/push`; a aba Segurança confere por `push_hook_ok`) |
| `TURNSTILE_SITE_KEY` | `config.js` | sim | CAPTCHA (cliente) |
| `TURNSTILE_SECRET_KEY` | painel Supabase | **não** | CAPTCHA (servidor) |
| `TURNSTILE_SECRET` | Cloudflare **Secret** (mesmo valor da linha acima) | **não** | `/api/verify` confere o CAPTCHA de comentários/denúncias |
| `CAPTCHA_HOOK_SECRET` | Cloudflare **Secret** + Vault `jb_captcha_hook_secret` | **não** | autoriza `/api/verify` a liberar envios (`captcha_grant`); com o segredo no Vault o banco passa a **exigir** o CAPTCHA |
| `GOOGLE_CLIENT_ID/SECRET` | painel Supabase | secret não | login Google |
| `SMTP_*` | painel Supabase | não | e-mails de auth |
| `service_role` | **nunca usar** | — | ignora RLS |

**Segredos dos dois lados** (`PUSH_HOOK_SECRET` ↔ `jb_push_hook_secret`, `CAPTCHA_HOOK_SECRET` ↔ `jb_captcha_hook_secret`): o valor tem de ser **idêntico**. Gere só com letras, números, `-` e `_` (`randomBytes(32).toString('base64url')`); cole sem espaço, quebra de linha ou aspas. Variável trocada no Cloudflare só vale num **deploy novo** (Deployments → Retry deployment); o endereço `xxxx.jornalbrasileiro.pages.dev` é um deploy fixo e guarda os valores antigos. O `GET` das Functions diz só se a variável **existe**, não se bate com o Vault: para isso, veja `net._http_response` (push: 401) e os logs de `captcha_grant` (CAPTCHA: 403 `sem permissão`). Caso real em 05-06/12/2026: [[CAPTCHA-Comentarios-e-Denuncias]], [[Notificacoes-e-Push]].

❓ Esta auditoria não confirmou quais desses segredos estão realmente cadastrados nos ambientes.
