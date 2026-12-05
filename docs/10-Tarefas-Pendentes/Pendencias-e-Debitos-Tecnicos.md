---
tags: [pendencias]
---

# Pendências e débitos técnicos

Origem: README ("Pendências e riscos conhecidos"), DEPLOY ("Limites conhecidos") e achados da auditoria (🔎).

## Configuração / operação
- [ ] SMTP próprio, Redirect URLs, template com `{{ .Token }}` (README: obrigatório para leitores reais) — ❓ estado atual.
- [ ] Segredos do push: Vault ✅ (URL **corrigida** em 04/12/2026; antes era o endereço de exemplo), Cloudflare ❓ (`VAPID_PRIVATE_KEY`, `PUSH_HOOK_SECRET`; a Function respondia 503).
- [ ] CAPTCHA de comentários/denúncias: cadastrar `TURNSTILE_SECRET` + `CAPTCHA_HOOK_SECRET` no Cloudflare **e** `jb_captcha_hook_secret` no Vault, juntos ([[CAPTCHA-Comentarios-e-Denuncias]]).
- [ ] Template **Magic Link** com `{{ .Token }}` para a recuperação do MFA por e-mail ([[Recuperacao-MFA-por-Email]]).
- [ ] Desligar o **Web Analytics** do Cloudflare (decisão de 04/12/2026; o beacon é bloqueado pela CSP).
- [ ] ⚠️ Site está em **lockdown** desde 02/12/2026 (ver [[Estado-Real-Supabase]]): confirmar se é intencional.
- [ ] Inserir amostras do JB Educa no banco publicado (confirmado vazio: 0 matérias, 0 tags).
- [ ] 🔎 Reconciliar as migrações aplicadas sem arquivo em `supabase/` (`jb_revoga_execute_funcoes_trigger`, `jb_drop_news_kind_idx`, `throttle_150_por_10min`, `jb_seguranca_min_age_search_path`, `11b_push_lotes_de_40`).
- [ ] 🔎 Decidir se `docs/` e `supabase/` devem ser servidos publicamente ([[Vulnerabilidades-e-Riscos]] #1).
- [ ] 🔎 Versionar (ou assumir como local) `CLAUDE.md` e `.gitignore`: ambos estão ignorados pelo git.

## Segurança
- [x] CAPTCHA no servidor para comentários e denúncias (04/12/2026: `/api/verify` + `captcha_grant`/`captcha_consume`; exigido depois dos segredos).
- [ ] CAPTCHA no servidor para a **newsletter**.
- [ ] Throttle em `hit_news`/`hit_site`.
- [ ] Limite por conta (não só global) em denúncias/newsletter.
- [x] Recuperação do MFA sem o app, pelo e-mail com espera de 24 h (04/12/2026, [[Recuperacao-MFA-por-Email]]).
- [ ] Códigos de recuperação **offline** do MFA (opcional, complementar).
- [x] Dispositivos conectados e encerrar sessões (04/12/2026, [[Sessoes-e-Dispositivos]]).
- [x] Banimento de contas e bloqueio de rede no painel (04/12/2026, [[Moderacao-de-Contas]]).
- [ ] Atualizar supabase-js (2.45.4) com teste completo.
- [ ] 🔎 Restringir `select` de `news` (ocultar `created_by`/`editors` a anon) ou aceitar o risco.
- [ ] 🔎 Revisar se `professor` deve ler tudo (`is_staff`).
- [ ] 🔎 Retenção do `audit_log`.
- [ ] Limpeza de imagens órfãs (`news-images`, `report-files`).

## Produto/engenharia
- [x] Paginação das listas na tela e no servidor para notificações e contas (04/12/2026, [[Paginacao]]).
- [ ] Paginação **no servidor** das matérias (exige mudar o contrato síncrono de `News.all()`).
- [ ] Sincronização automática das fontes RSS (hoje manual; precisaria de Cron Trigger/agendador) ([[Integracoes-RSS]]).
- [ ] Aplicar a aparência antes da primeira pintura (hoje chega depois de `site_status`).
- [ ] Foto de perfil como data URL em `profiles` (migrar para Storage).
- [ ] Substituir `document.execCommand` do editor.
- [ ] Referência de autores por nome → FK/ID.
- [ ] `JB.BADGES` (lista fixa) vs catálogo `badges` do banco: unificar.
- [ ] 🔎 `03_promover_admin.sql`: incluir `professor` na conferência.
- [ ] 🔎 `reports.attachment` (legado) ainda recebe insert: remover quando seguro.
- [ ] Suíte de testes versionada ([[Situacao-dos-Testes]]).
- [ ] Futebol: chave própria TheSportsDB.
- [ ] Proteção contra senhas vazadas (Security Advisor aponta desligada; pode exigir plano Pro).
- [ ] 🔎 Decidir o que fazer com os PNG originais em `assets/img/JB/` (≈2 MB cada, não usados): não commitar ou mover para fora da saída publicada.

## Concluído em 04/12/2026 (plano `Fixes.md`)
- [x] Logout que não funcionava (`Notifications` não importado em `layout.js`) — [[Layout-Cabecalho-Rodape]].
- [x] Diagnóstico e correção do push (URL do Vault; diagnóstico `GET /api/push`; falhas no log) — falta só o Cloudflare.
- [x] Integrações RSS com aprovação obrigatória do administrador — [[Integracoes-RSS]].
- [x] Visibilidade do JB Educa e painel de aparência (decorações, mensagem, agenda, prévia, restaurar) — [[Aparencia-do-Site]].
- [x] Imagens institucionais novas (WebP) em Sobre, Denúncias e Institucional.
- [x] Dólar pela PTAX do Banco Central + cópia de reserva nas cotações — [[Servicos-Tempo-Cotacoes-Futebol]].
- [x] Cotações quebradas no Cloudflare (AwesomeAPI 429, BC 403): fontes de reserva em `ext.js` + `AWESOMEAPI_KEY` opcional (05/12/2026) — [[Servicos-Externos]].
- [x] Redesign P1+P2 (05/12/2026): `style.css` por componente, tokens (raios, rótulos, hovers), superfície base, cabeçalho, rótulos; rolagem horizontal corrigida no Educa (1440 px) e no painel (320 px) — [[CSS-Temas-e-Acessibilidade]].
- [x] Redesign, entrega 1 (05/12/2026): nova capa, editoria em caixa normal e cartões sem caixa em todo o portal — [[CSS-Temas-e-Acessibilidade]].
- [x] Redesign, entrega 2 (05/12/2026): temas sazonais com cordão acima do cabeçalho e do rodapé, motivo próprio por data — [[Aparencia-do-Site]].
- [x] Redesign, entrega 3 (05/12/2026): aba Aparência com cartões de tema, período sugerido e prévia real da capa — [[Aparencia-do-Site]].
- [x] `'self'` em `frame-src` (autorizado em 05/12/2026) para a prévia da capa na aba Aparência — [[CSP-e-Cabecalhos]].
- [ ] Depois do próximo deploy: conferir no site publicado a prévia com conta real de administrador, o Turnstile completando o desafio no domínio real e um vídeo do YouTube (roteiro em `docs/DEPLOY.md`).
- [ ] Depois: página Sobre com as fotos de `assets/img/JB/` (Herofundo, Fachada, Estúdio, Reportagem); *skeletons* de carregamento.
- [ ] Cadastrar `AWESOMEAPI_KEY` (Secret) no Cloudflare e conferir `/api/ext?src=rates` e `?src=ptax` no site publicado.
- [x] Campo "Relato detalhado" com altura limitada — [[Denuncias]].
- [x] Erros de console: Insights (desligar no painel), fontes/`content.js` (antivírus), "Notifications is not defined" (corrigido) — [[CSP-e-Cabecalhos]].
