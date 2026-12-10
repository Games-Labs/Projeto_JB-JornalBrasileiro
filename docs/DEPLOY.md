# Publicando o JB: Supabase (banco/login) + Cloudflare Pages (site)

O site continua HTML/CSS/JS puro, sem build. O **Supabase** guarda notícias, usuários, comentários etc.
O **Cloudflare Pages** só serve os arquivos estáticos.

> Sem chaves em `assets/js/config.js`, o site roda no **modo de demonstração local** (offline, dados só no `localStorage` do navegador, login simulado). Para o site publicado, use sempre o Supabase.

## 1. Supabase

1. Crie uma conta em <https://supabase.com> e um **New project** (guarde a *Database password* num gerenciador de senhas; o site não usa).
2. Abra **SQL Editor → New query**, cole o conteúdo de [`supabase/01_schema.sql`](../supabase/01_schema.sql) e clique **Run**. Ele cria tabelas, RLS, privilégios mínimos, o bucket público de imagens `news-images` e o bucket **privado** `report-files` (anexos das denúncias) do Storage.
   - **Projeto criado com uma versão anterior?** Não rode o 01 de novo: rode só as atualizações que faltam, nesta ordem (todas idempotentes, não apagam dados): [`supabase/04_auditoria_seguranca.sql`](../supabase/04_auditoria_seguranca.sql) (auditoria de segurança) [`supabase/05_secoes_editoriais.sql`](../supabase/05_secoes_editoriais.sql) (tipos de conteúdo, ao vivo, checagem, agendamento, autores e versões) [`supabase/07_hierarquia.sql`](../supabase/07_hierarquia.sql) (cargos coordenador/jornalista, perfis públicos e selo) e [`supabase/08_seguranca.sql`](../supabase/08_seguranca.sql) (MFA obrigatório para a equipe, idade mínima, auditoria, limites contra spam e formatos de imagem) e [`supabase/09_editor_video_comentarios.sql`](../supabase/09_editor_video_comentarios.sql) (vídeo do YouTube nas matérias e edição do próprio comentário) e [`supabase/10_equipe_selos_lockdown.sql`](../supabase/10_equipe_selos_lockdown.sql) (selos de perfil, perfis oficiais da redação, coautores e colaboradores de edição, modo lockdown, comentários e denúncias só com conta e anexos reais nas denúncias, no bucket privado `report-files`) e [`supabase/11_divisoes_tags_notificacoes.sql`](../supabase/11_divisoes_tags_notificacoes.sql) (JB Educa e cargo Professor, créditos de edição, catálogo de selos e tags, seguir matérias, notificações e push, visitas do site) e [`supabase/12_contas_moderacao_config.sql`](../supabase/12_contas_moderacao_config.sql) (dispositivos conectados, recuperação do MFA pelo e-mail, banimentos e bloqueio de rede, CAPTCHA de comentários e denúncias conferido no servidor, aparência do site e integrações RSS) e [`supabase/14_cor_mensagem_topo.sql`](../supabase/14_cor_mensagem_topo.sql) (cor da mensagem no topo, escolhida numa paleta fixa) e [`supabase/15_manchete_so_coordenacao.sql`](../supabase/15_manchete_so_coordenacao.sql) (só a coordenação muda a manchete da capa, também pela API) e [`supabase/16_professor_so_educa.sql`](../supabase/16_professor_so_educa.sql) (o professor só lê o JB Educa e não passa pelo lockdown) e [`supabase/17_mfa_codigos_recuperacao.sql`](../supabase/17_mfa_codigos_recuperacao.sql) (códigos de recuperação do MFA; recuperação pelo e-mail com senha e aprovação do admin para a equipe) e [`supabase/18_denuncias_anonimas.sql`](../supabase/18_denuncias_anonimas.sql) (anonimato das denúncias garantido pelo banco) e [`supabase/19_limites_retencao_cargos.sql`](../supabase/19_limites_retencao_cargos.sql) (limites por conta e por rede em denúncias, newsletter, leituras e visitas; auditoria guardada por um ano; segredos do Vault com 32+ caracteres; CAPTCHA na newsletter; último administrador protegido; lockdown do administrador só desligado por administrador; autoria interna das matérias fora da API pública; limpeza de arquivos sem uso) e [`supabase/20_fotos_de_perfil_storage.sql`](../supabase/20_fotos_de_perfil_storage.sql) (foto de perfil no bucket público `avatars`; o site novo funciona com e sem ela) [`supabase/21_rss_automatico.sql`](../supabase/21_rss_automatico.sql) (sincronização automática das fontes RSS a cada hora pelo `pg_cron`; sem os segredos do passo 8, continua manual) e [`supabase/22_monitor_segredos_indices.sql`](../supabase/22_monitor_segredos_indices.sql) (de hora em hora confere se os segredos do Cloudflare batem com o Vault e se o RSS automático está andando, e avisa os administradores no sino e no push; índices sugeridos pelo Advisor; pode ser aplicada a qualquer momento). **Rode a 19 junto com a publicação do site novo**: depois dela o site antigo deixa de carregar as matérias (pede colunas que saem da API) e de inscrever na newsletter com o CAPTCHA ligado; o site novo funciona com e sem a 19. **Rode 16, 17 e 18 junto com a publicação do site novo**: a 17 troca a função do pedido de recuperação do MFA, e o site antigo deixa de conseguir registrar pedidos (o novo funciona com e sem a 17). Sem o 14 o site usa a cor padrão e a aba Aparência avisa. Sem o 15 nada muda para o usuário (o editor já esconde a manchete de quem não é da coordenação). Sem o 12 o site continua no ar, mas as abas novas do painel e as seções novas da Segurança da conta avisam que falta a migração. Sem o 11 o site continua no ar, mas sem JB Educa, tags, notificações e estatísticas de visitas (o console avisa). Sem o 10 o site continua no ar sem essas funções (o console avisa); **com o site novo publicado antes do 10, visitantes ainda conseguem comentar e denunciar sem conta pelo banco**, então rode o 10 junto com o deploy. Sem o 09 o site continua no ar, mas sem vídeo e sem edição de comentário (o console avisa). Sem o 05 e o 07, o site novo não carrega as notícias. **Atenção ao 08:** depois dele, toda a equipe (inclusive o administrador) só tem os poderes da redação depois de confirmar a idade e ativar a verificação em duas etapas pelo site novo (`pages/seguranca.html`).
3. (Opcional) Faça o mesmo com [`supabase/02_seed.sql`](../supabase/02_seed.sql) para carregar as 17 notícias de demonstração e com [`supabase/06_exemplos_secoes.sql`](../supabase/06_exemplos_secoes.sql) para os autores e as matérias de exemplo das seções (ao vivo, editorial, opinião, análise, entrevista e checagens) e, na parte 2, os materiais de exemplo do JB Educa e as tags.
4. **Authentication → Sign In / Providers → Email**:
   - Para um trabalho acadêmico é mais simples **desligar "Confirm email"**; assim o cadastro já entra logado.
   - Se deixar ligado, o site avisa "confirme seu e-mail" e o link do e-mail usa a *Site URL* (passo 7).
5. **Project Settings → API** (ou *API Keys*): copie a **Project URL** e a chave **anon / publishable**.
6. Cole as duas em [`assets/js/config.js`](../assets/js/config.js):

   ```js
   window.JB_CONFIG = {
       SUPABASE_URL: 'https://SEU-PROJETO.supabase.co',
       SUPABASE_ANON_KEY: 'sua-chave-anon-ou-publishable',
       TURNSTILE_SITE_KEY: 'chave-do-site-do-turnstile'   // passo "Segurança" abaixo; '' = sem CAPTCHA
   };
   ```

   - Pode commitar: a chave anon é pública por design.
   - **Nunca** use a `service_role` / `secret` aqui nem em nenhum arquivo do repositório.
7. Depois de publicar no Cloudflare (passo abaixo), volte em **Authentication → URL Configuration** e coloque:
   - **Site URL:** `https://SEU-SITE.pages.dev`
   - **Redirect URLs:** `https://SEU-SITE.pages.dev/**` (e `http://localhost:8080/**` / `http://localhost:3000/**` se testar local)
   - Isso é **obrigatório** para a confirmação de cadastro e para a recuperação de senha: o site pede ao Supabase para voltar a `pages/login.html` e `pages/redefinir-senha.html`. Endereço fora da lista é ignorado e o Supabase manda o usuário para a *Site URL* (e a redefinição não abre).

### Recuperação de senha ("Esqueci minha senha")

O fluxo usa só o Supabase Auth: `resetPasswordForEmail()` envia um e-mail com **código de verificação** e **link**. O leitor escolhe:

- **Código:** digita o código em `pages/recuperar-senha.html`; o Supabase o confere (`verifyOtp` com `type: 'recovery'`) e abre uma sessão de recuperação na própria página. Não depende das Redirect URLs, então funciona também em teste local.
- **Link:** abre `pages/redefinir-senha.html` com a sessão de recuperação (precisa das URLs do passo 7). O site usa o fluxo **PKCE**: o link só abre a sessão **no mesmo navegador** em que a pessoa pediu a recuperação (em outro aparelho, a página orienta a usar o código). O mesmo vale para o link de confirmação do cadastro (em outro navegador o e-mail é confirmado e a pessoa entra com a senha). Os modelos de e-mail não mudam (`{{ .ConfirmationURL }}` já gera o link certo). Links pedidos antes da publicação do site com PKCE deixam de funcionar: peça outro.

Nos dois casos `updateUser()` grava a senha nova e o site encerra todas as sessões da conta (inclusive em outros aparelhos). Código errado, vencido, já usado ou de e-mail sem conta recebe a mesma resposta. Configure no painel:

1. **URLs** — passo 7 acima.
2. **SMTP próprio (necessário para usuários reais)** — **Authentication → Emails → SMTP Settings**. O servidor de e-mail padrão do Supabase só entrega para e-mails da **equipe do projeto** e tem limite de poucos e-mails por hora: sem SMTP próprio, leitores comuns **não recebem** o código nem o link (nem o de confirmação de cadastro). Serviços com plano gratuito: Resend, Brevo, SendGrid; ou o SMTP de uma conta de e-mail. Depois de configurar, ajuste **Authentication → Rate Limits → emails por hora**.
3. **Modelo do e-mail (obrigatório para o código)** — **Authentication → Emails → Templates → Reset Password**. O modelo padrão só tem o link; inclua `{{ .Token }}` para o código aparecer. Assunto sugerido: `Recuperação de senha — Jornal Brasileiro`. Corpo sugerido:

   ```html
   <h2>Recuperação de senha</h2>
   <p>Recebemos um pedido para criar uma nova senha na sua conta do Jornal Brasileiro.</p>
   <p>Seu código de verificação:</p>
   <p style="font-size:28px;font-weight:700;letter-spacing:6px">{{ .Token }}</p>
   <p>Digite o código na página "Esqueci minha senha" ou, se preferir, <a href="{{ .ConfirmationURL }}">clique aqui para criar a nova senha</a>.</p>
   <p>O código e o link valem por tempo limitado e só podem ser usados uma vez. Se você não pediu, ignore este e-mail: sua senha continua a mesma.</p>
   ```
4. **Validade e tamanho do código** — **Authentication → Sign In / Providers → Email → Email OTP Expiration** (padrão 3600 s) e **Email OTP Length** (6 a 10 dígitos; o site aceita qualquer um). Link vencido ou já usado mostra a tela "Link expirado ou já utilizado"; código vencido mostra o aviso na própria página. O Supabase também limita as tentativas de verificação por IP (**Authentication → Rate Limits**).
5. **Senhas** — veja "Segurança" abaixo (8+ caracteres com minúscula, maiúscula, número e símbolo).

6. **Recuperação do MFA pelo e-mail (migração 12)** — quem perde o app autenticador recebe um **código** por e-mail em `pages/seguranca.html`. Em **Authentication → Emails → Templates → Magic Link**, inclua `{{ .Token }}` (o modelo padrão só tem o link), por exemplo: `<p>Seu código do Jornal Brasileiro: <strong style="font-size:24px;letter-spacing:4px">{{ .Token }}</strong></p><p>Ou <a href="{{ .ConfirmationURL }}">clique aqui</a>.</p>`. O link do e-mail volta para `pages/seguranca.html?recuperar=1`, já coberto pela Redirect URL `https://SEU-SITE.pages.dev/**` do passo 7. Sem SMTP próprio, só a equipe do projeto recebe esse e-mail.

Por segurança, a tela "Esqueci minha senha" responde sempre a mesma coisa, exista ou não a conta. Se um e-mail não chegar, veja **Authentication → Logs** no painel (é lá que aparecem erros de SMTP).

**Teste completo:** cadastre uma conta com um e-mail seu → **Entrar → Esqueci minha senha** → digite o código do e-mail e a nova senha (ou abra o link) → entre com ela (a antiga deve falhar).

### Segurança: CAPTCHA, verificação em duas etapas, Google e senhas

Faça nesta ordem: **publique o site novo primeiro** e só depois ligue o CAPTCHA (um site antigo, sem o desafio, deixaria de conseguir fazer login).

1. **CAPTCHA (Cloudflare Turnstile)** — no painel do Cloudflare, **Turnstile → Add widget**: domínio do site (`SEU-SITE.pages.dev`; para testar local, inclua `localhost`), modo *Managed*. Copie a **Site key** para `TURNSTILE_SITE_KEY` em `config.js` (pública) e a **Secret key** para o Supabase: **Authentication → Attack Protection → Enable CAPTCHA protection → Cloudflare Turnstile → Secret** e salve. O site passa a pedir o desafio no login, cadastro, "Esqueci minha senha" e troca de senha; quem confere o token é o Supabase. A aba **Segurança** do painel mostra se o Supabase está exigindo.
2. **Verificação em duas etapas (MFA)** — **Authentication → Multi-Factor**: deixe **TOTP (App Authenticator)** com *Enroll* e *Verify* ligados. Obrigatória para a equipe (o banco recusa as ações da redação sem uma sessão verificada) e opcional para leitores, em `pages/seguranca.html`. Se alguém perder o aparelho, ela mesma recupera pelo e-mail em `pages/seguranca.html` (código + espera de 24 h, migração 12; precisa do modelo de e-mail do item 6 da recuperação de senha). Em último caso, um administrador ainda pode remover o fator em **Authentication → Users → (pessoa)**.
3. **Login com o Google** — no [Google Cloud Console](https://console.cloud.google.com/apis/credentials): *Create credentials → OAuth client ID → Web application*; em **Authorized redirect URIs** coloque `https://SEU-PROJETO.supabase.co/auth/v1/callback` (aparece na tela do provedor no Supabase). Copie *Client ID* e *Client secret* para **Authentication → Sign In / Providers → Google** e ligue. As **Redirect URLs** do passo 7 precisam incluir o site (o Google volta para `pages/login.html`). O botão "Entrar com o Google" só aparece quando o provedor está ligado. Quem entra pelo Google confirma a idade no primeiro acesso.
4. **Senhas** — **Authentication → Sign In / Providers → Email**: *Minimum password length* **8** e *Password requirements* **Lowercase, uppercase letters, digits and symbols** (as mesmas regras do site, em `PASSWORD_MIN`/`util.passwordIssues` de `storage.js`). Ligue também **Leaked password protection** (o Security Advisor do Supabase aponta que está desligada; em alguns planos a opção só aparece no Pro).
5. **Limites de tentativas** — **Authentication → Rate Limits**: o Supabase limita por IP os logins/cadastros, as verificações de código e os e-mails. O site soma uma espera crescente depois de 5 senhas erradas seguidas, e o banco limita comentários (5 por minuto por conta), denúncias, newsletter e comentários de visitantes (150 de cada a cada 10 minutos, somando o site inteiro).
4b. **Troca de senha segura (recomendado)** — **Authentication → Sign In / Providers → Email → Secure password change**: ligue. Quem trocar a senha numa sessão com mais de 24 h recebe um código por e-mail (modelo **Reauthentication**, que já traz `{{ .Token }}`) e o site mostra o campo "Código do e-mail" em Minhas Informações. Como o site confere a senha atual com um login novo antes de trocar, na prática o código quase nunca é pedido. **Não** ligue a opção de exigir a senha atual no servidor sem testar: a recuperação de senha não tem a senha atual.
6. **Idade mínima (16 anos)** — imposta pelo banco (`check_signup_age` e `confirm_age`); não há configuração no painel. Para mudar, altere `min_age()` no SQL e `MIN_AGE` em `storage.js`.

7. **CAPTCHA em comentários, denúncias e newsletter (migrações 12 e 19)** — conferido no servidor pela Function [`functions/api/verify.js`](../functions/api/verify.js). Faça os três passos **juntos**:
   1. Gere um segredo aleatório: `node -e "console.log(require('crypto').randomBytes(32).toString('base64url'))"`.
   2. No Cloudflare (**Settings → Variables and Secrets**, tipo *Secret*): **`TURNSTILE_SECRET`** (a mesma *Secret key* do Turnstile usada no Supabase) e **`CAPTCHA_HOOK_SECRET`** (o segredo do passo 1). Publique de novo.
   3. No Supabase, **SQL Editor**: `select vault.create_secret('<o mesmo valor de CAPTCHA_HOOK_SECRET>', 'jb_captcha_hook_secret');`
   Os dois valores precisam ser **idênticos**: use o segredo do passo 1 (só letras, números, `-` e `_`; caracteres como `$`, `#`, `!` ou aspas costumam mudar ao colar) e cole sem espaços nem aspas. Variável trocada no Cloudflare só vale depois de **publicar de novo** (Deployments → Retry deployment). Para trocar um segredo que já existe no Vault: `select vault.update_secret((select id from vault.secrets where name = 'jb_captcha_hook_secret'), '<valor novo>');`. Se não baterem, todo comentário e denúncia é recusado e o leitor vê "problema de configuração"; o log da Function (**Functions → Real-time logs**) mostra `JB captcha: CAPTCHA_HOOK_SECRET diferente…`.
   O segredo precisa ter **32 caracteres ou mais** (o do passo 1 tem 43): desde a migração 19, segredo menor no Vault é ignorado e a aba Segurança mostra o item em vermelho. A aba também avisa quando o valor do Cloudflare é **diferente** do Vault (a Function confere pela função `hook_secret_matches`, sem revelar o segredo). O mesmo vale para `jb_push_hook_secret`/`PUSH_HOOK_SECRET`.
   **Falhar fechado (opcional, migração 19):** `update public.site_settings set captcha_enforced = true where id = 1;` faz o banco exigir o CAPTCHA mesmo se o segredo do Vault sumir (aí comentários, denúncias e inscrições são recusados até o segredo voltar). Para desligar, troque `true` por `false`.
   Enquanto o segredo do Vault não existe (e `captcha_enforced` está desligado), o banco não exige o CAPTCHA nesses envios. Com o Vault configurado e o Cloudflare **sem** as variáveis, comentários e denúncias são recusados: a aba **Segurança** do painel mostra o item "CAPTCHA em comentários e denúncias" em vermelho nesse caso.

8. **Sincronização automática das fontes RSS (migração 21, opcional)** — o `pg_cron` do Supabase chama a Function `/api/rss` a cada hora (minuto 7); ela sincroniza até 5 fontes aprovadas e ativas que estão há mais de 50 minutos sem atualizar. Faça os três passos juntos:
   1. Gere um segredo como no passo 7 (43 caracteres; mínimo 32).
   2. No Cloudflare (**Settings → Variables and Secrets**, tipo *Secret*): **`RSS_HOOK_SECRET`** = esse segredo. Publique de novo.
   3. No Supabase, **SQL Editor**: `select vault.create_secret('https://SEU-SITE.pages.dev/api/rss', 'jb_rss_hook_url');` e `select vault.create_secret('<o mesmo segredo>', 'jb_rss_hook_secret');`.
   Alternativa sem expor o segredo: gere-o direto no banco — `select vault.create_secret(translate(rtrim(encode(extensions.gen_random_bytes(32), 'base64'), '='), '+/', '-_'), 'jb_rss_hook_secret');` — e copie o valor do Vault (**Project Settings → Vault**, botão de revelar) para o `RSS_HOOK_SECRET` do Cloudflare.
   Com a migração 22, se o RSS automático parar por mais de 3 horas, os administradores recebem o aviso "RSS automático parado".
   Sem esses segredos nada é chamado (a sincronização continua só pelo botão do painel). Para conferir: `select * from cron.job_run_details order by start_time desc limit 5;` e `select status_code, content from net._http_response order by created desc limit 5;` (401 = segredo diferente; 503 = falta o `RSS_HOOK_SECRET`). O log da Function mostra `JB rss: …`.

### Criar o primeiro administrador/editor

1. No site publicado, cadastre-se em **Cadastre-se** (use um e-mail seu e uma senha forte).
2. No **SQL Editor**, abra [`supabase/03_promover_admin.sql`](../supabase/03_promover_admin.sql), troque o e-mail pelo seu e rode.
3. Saia e entre de novo: o menu passa a mostrar **Painel Administrativo**. No primeiro acesso o site leva a **Segurança da conta** para confirmar a idade (se a conta for antiga ou do Google) e ativar a verificação em duas etapas; só então o painel libera.

Não existe conta/senha padrão, e o cargo de administrador não pode ser dado pela API do site (só pelo SQL Editor).

### Cargos da redação (coordenador, jornalista e professor)

Depois de ter um administrador, os outros cargos são dados pelo próprio site: **Painel Administrativo → Equipe e cargos**. A pessoa precisa ter se cadastrado antes.

| Cargo | O que faz | Quem dá o cargo |
|---|---|---|
| **Administrador** | Tudo, inclusive banir equipe (menos outros administradores), bloquear redes (IP), aprovar fontes RSS e mudar a aparência do site | Só o SQL Editor (`03_promover_admin.sql`) |
| **Coordenador** | Publica, arquiva, corrige e exclui matérias (também do JB Educa); denúncias, comentários, autores, selos e tags; coloca e tira jornalistas e professores; selos de perfil; modo lockdown; bane **leitores**; cadastra e sincroniza fontes RSS | Administrador |
| **Jornalista** | Cria e edita as próprias matérias até “Aprovada” (quem publica é o coordenador) | Administrador ou coordenador |
| **Professor** | Igual ao jornalista, só no JB Educa (aulas e exercícios) | Administrador ou coordenador |
| **Leitor** | Conta comum | Padrão do cadastro |

As regras valem no banco (RLS e a função `set_member_role`), não só na tela; ninguém muda o próprio cargo, e cada mudança fica registrada na tabela `role_changes`.

## 2. Cloudflare Pages

1. Suba o repositório para o GitHub (com o `config.js` já preenchido).
2. <https://dash.cloudflare.com> → **Workers & Pages → Create application → Pages → Connect to Git** (na tela nova, é o link *"Looking to deploy Pages? Get started"*).
3. Escolha o repositório e configure:

   | Campo | Valor |
   |---|---|
   | Production branch | `main` |
   | Framework preset | `None` |
   | Build command | *(vazio)* |
   | Build output directory | `/` |

4. **Save and Deploy**. Cada `git push` na `main` publica sozinho. O endereço é `https://NOME.pages.dev`.
   A pasta [`functions/`](../functions) é publicada junto (Pages Functions, sem configuração): `functions/pages/noticia.js` coloca título, resumo e imagem de cada matéria no HTML para a prévia de links (WhatsApp, X, Facebook). Ela usa a mesma URL e chave **pública** do `config.js`; se trocar de projeto Supabase, troque também ali (ou defina as variáveis `SUPABASE_URL` e `SUPABASE_ANON_KEY` em **Settings → Variables and Secrets**). O modelo [`exemplosecret.env`](../exemplosecret.env) lista essas variáveis e as credenciais que vão no painel do Supabase (SMTP, Google, chave secreta do Turnstile): copie-o para `.env` (ignorado pelo git), preencha a cópia e nunca faça commit dela. As outras Functions completam a prévia das demais páginas (`pages/[[path]].js`, `index.js`) e geram `/sitemap.xml` e `/robots.txt` com o endereço real do site; as peças comuns ficam em `functions/_lib/seo.js`. Teste com o *Sharing Debugger* do Facebook ou colando o link no WhatsApp. **O WhatsApp e o Facebook guardam a prévia de cada link por dias:** um link compartilhado antes do deploy continua com a prévia antiga; para conferir, use um link novo (outra matéria, ou acrescente `&v=2` ao endereço) ou peça "Scrape Again" no Sharing Debugger. Use o endereço de produção (`NOME.pages.dev`), não o de uma prévia de branch. O plano gratuito do Cloudflare inclui 100 mil execuções de Functions por dia (só as páginas HTML passam por elas; imagens, CSS e JS não).

   **Buscadores:** cadastre o site no [Google Search Console](https://search.google.com/search-console) e envie `https://NOME.pages.dev/sitemap.xml`.

   **PWA:** o `sw.js` (raiz) é registrado pelo `layout.js` só no site publicado. Ele busca tudo na rede primeiro e só usa a cópia guardada sem internet, então um deploy novo aparece na hora. Para desativá-lo, apague o `sw.js` e o registro no `layout.js`. O `404.html` usa caminhos absolutos (`/assets/...`) porque o Cloudflare o entrega em qualquer endereço.
5. Volte ao passo 7 do Supabase e informe esse endereço.

### Serviços (tempo, cotações, futebol, Hoje na História)

Funcionam sem configuração: a Function [`functions/api/ext.js`](../functions/api/ext.js) busca os dados (Open-Meteo, ViaCEP, AwesomeAPI, **PTAX do Banco Central**, TheSportsDB e Wikipédia), só das fontes e parâmetros da lista dela, e guarda cada resposta no cache do Cloudflare (de 5 minutos, nas cotações, a 1 dia, nos dados das competições). O dólar oficial vem da PTAX (cotação mais recente dos últimos 10 dias numa consulta só: fim de semana e feriado mostram o último dia útil). A AwesomeAPI recusa (429) os IPs compartilhados do Cloudflare e o Banco Central (403) também: **crie uma chave gratuita em [awesomeapi.com.br](https://awesomeapi.com.br) e cadastre-a como `AWESOMEAPI_KEY`** em **Settings → Variables and Secrets** (tipo *Secret*), depois faça um novo deploy. Sem a chave, as moedas vêm de uma fonte de reserva com valores diários (Currency API), sem compra/venda separadas, e as criptomoedas do Mercado Bitcoin, e a página avisa; a PTAX tem como reserva o par `USD-BRLPTAX` da própria AwesomeAPI, que também depende da chave. Para conferir, abra `/api/ext?src=rates` e `/api/ext?src=ptax` no site publicado: devem responder 200 (com a reserva, o JSON das moedas traz `"_jb":{"source":"fawaz"…}`). Se todas as fontes caírem, a Function entrega a última resposta boa por até 2 dias, marcada com `X-JB-Stale`. O navegador ainda guarda a última cópia (`jb_ext`) e a mostra, com aviso, se a fonte cair. O futebol usa a chave pública de testes da TheSportsDB (`123`), que limita a classificação aos primeiros colocados; com uma chave própria, defina a variável **`THESPORTSDB_KEY`** em **Settings → Variables and Secrets** (tipo *Secret*). A cidade aproximada vem de [`functions/api/local.js`](../functions/api/local.js) (dados de localização do próprio Cloudflare, sem guardar nada) e só é pedida com o consentimento “Localização aproximada”.

### Notificações com o site fechado (Web Push)

O sino do site funciona sem nada disto. Para os avisos chegarem também com o site fechado:

1. Gere um par de chaves VAPID (uma vez): `npx web-push generate-vapid-keys`. A **pública** vai em `VAPID_PUBLIC_KEY` no [`config.js`](../assets/js/config.js) (pode commitar). A **privada** nunca vai para o repositório.
2. Invente um segredo longo e aleatório para o gancho (ex.: `node -e "console.log(require('crypto').randomBytes(32).toString('base64url'))"`).
3. No Cloudflare, **Settings → Variables and Secrets**, crie os *Secrets* **`VAPID_PRIVATE_KEY`** (a privada) e **`PUSH_HOOK_SECRET`** (o segredo do passo 2). Se trocar a chave pública, crie também **`VAPID_PUBLIC_KEY`**. Faça um novo deploy para valerem. `PUSH_HOOK_SECRET` e `jb_push_hook_secret` (passo 4) precisam ser **idênticos** (mesmo cuidado do CAPTCHA, seção 7); se não forem, o banco recebe **401** do `/api/push` (`select status_code, content from net._http_response order by created desc limit 5;`) e nenhum push sai, mesmo com o painel verde.
4. No Supabase, **SQL Editor**, guarde no Vault o endereço e o mesmo segredo (não deixe os valores em arquivo):
   ```sql
   select vault.create_secret('https://SEU-SITE.pages.dev/api/push', 'jb_push_hook_url');
   select vault.create_secret('<o mesmo valor de PUSH_HOOK_SECRET>', 'jb_push_hook_secret');
   ```
5. Confira em **Painel → Segurança**: o item “Notificações push” fica verde e mostra quantos aparelhos estão inscritos. Ele fica **vermelho** se faltar `VAPID_PRIVATE_KEY`/`PUSH_HOOK_SECRET` no Cloudflare (o painel consulta `GET /api/push`, que diz só se os segredos existem) ou se o `jb_push_hook_url` do Vault não apontar para `https://ESTE-SITE/api/push`. Para corrigir um endereço errado: `select vault.update_secret((select id from vault.secrets where name = 'jb_push_hook_url'), 'https://SEU-SITE.pages.dev/api/push');`. Falhas de envio aparecem em **Workers & Pages → (projeto) → Functions → Real-time logs** (`JB push: …`).

O banco chama a Function pelo `pg_net` em lotes de 40 aparelhos (limite de pedidos por execução no plano gratuito do Cloudflare); endereços recusados pelo navegador (404/410) são apagados sozinhos. No iPhone, o push só funciona com o JB instalado na tela de início (iOS 16.4+).

### Integrações RSS

Sem configuração extra. A coordenação cadastra fontes em **Painel → Integrações RSS**; um **administrador** aprova; depois de ativar, "Sincronizar agora" chama a Function [`functions/api/rss.js`](../functions/api/rss.js), que baixa o feed (só https, sem endereços internos, 8 s, 1,5 MB) e grava título, resumo em texto e link. Não há sincronização automática: repita pelo painel quando quiser atualizar. Só funciona no site publicado (ou com `npx wrangler pages dev .`).

### Web Analytics do Cloudflare

Deixe **desligado** (Workers & Pages → projeto → **Metrics → Web Analytics**, ou *Analytics & Logs → Web Analytics*). O Cloudflare injeta o script `static.cloudflareinsights.com/beacon.min.js`, que a CSP do `_headers` bloqueia de propósito (só scripts do próprio site): com ele ligado, o console mostra erro de CSP em todas as páginas. As visitas já são contadas pelo próprio site (aba Audiência). Erros de fonte e de `content.js` vistos só em alguns computadores vêm de extensões ou antivírus que injetam scripts na página, não do site.

### Cabeçalhos de segurança (`_headers`)

O arquivo [`_headers`](../_headers) aplica no Cloudflare: **Content-Security-Policy** (só scripts do próprio site; conexões só com o Supabase do projeto), HSTS, `nosniff`, proteção contra *clickjacking*, `Referrer-Policy` e `Permissions-Policy`. Cuidados:

- **Trocou de projeto Supabase?** Atualize o endereço em `connect-src` no `_headers`, senão o site não consegue falar com o banco.
- **Alterou o script inline de tema** do `<head>` (mesmo um espaço)? Recalcule o hash `sha256-...` em `script-src`, senão o tema escuro deixa de ser aplicado antes da página aparecer:

  ```
  node -e "const c=require('fs').readFileSync('index.html','utf8').match(/<script>(try\{.*?)<\/script>/)[1];console.log('sha256-'+require('crypto').createHash('sha256').update(c).digest('base64'))"
  ```
- Não use `onclick=`/`style` com JavaScript inline em HTML novo: a CSP bloqueia handlers inline (use `addEventListener`).
- `https://www.youtube-nocookie.com` em `frame-src` é o player dos vídeos das matérias (só carrega quando o leitor clica).
- As fontes ficam em `assets/fonts/`; por isso `style-src`/`font-src` não liberam mais o Google Fonts.
- `https://challenges.cloudflare.com` em `script-src` e `frame-src` é o CAPTCHA (Turnstile). Sem ele, o desafio não aparece e o login falha quando o Supabase exige CAPTCHA.
- `'self'` em `frame-src` (05/12/2026) é a prévia da capa na aba **Aparência do site**. Não mexa em `frame-ancestors 'self'`. Depois do deploy, confira: aba Aparência → escolher um tema → a prévia mostra a capa com o cordão (Computador/Celular, Claro/Escuro); login com o Turnstile; um vídeo de matéria tocando. Se a prévia aparecer escondida com aviso, a CSP publicada está sem `'self'` em `frame-src`.

## 3. Testar localmente

O login do Supabase é mais confiável em `http://` do que em `file://`:

```
npx serve .          # ou a extensão Live Server do VS Code
```

O `_headers` e a pasta `functions/` só valem no Cloudflare; localmente a CSP não é aplicada e a prévia de links não é montada (o site funciona igual). Para testar os dois como no Cloudflare: `npx wrangler pages dev .` na raiz do projeto.

## 4. Conferir a segurança (RLS)

No painel do Supabase, **Table Editor**: todas as tabelas devem mostrar *RLS enabled*; em **Advisors → Security Advisor** só devem restar os avisos intencionais sobre funções `SECURITY DEFINER` que o site chama de propósito (`hit_news`, `hit_site`, `push_subscribe`, `push_unsubscribe`, `push_gone` (exige o segredo do gancho), `delete_my_account`, `confirm_age`, `log_account_event`, `security_overview`, `public_profile`, `staff_profiles`, `list_members`, `set_member_role` e as de cargo, que checam permissão por dentro), os **helpers das políticas** (`account_ok`, `is_admin`, `is_editor`, `is_staff`, `is_newsroom`, `my_role`, `site_locked`, `report_upload_ok`: as políticas RLS os chamam como `anon`/`authenticated`, e eles só devolvem o cargo ou o estado do próprio chamador) e a proteção contra senhas vazadas (plano Pro). Teste deslogado em aba anônima:

- Não deve aparecer matéria em rascunho, nem matéria agendada (publicada com data futura), em lugar nenhum.
- `pages/admin.html` (e as outras páginas `admin-*.html`) mostra "acesso restrito" e, mesmo forçando pela API, o banco recusa escrita.

## Recomeçar do zero

No SQL Editor:

```sql
drop table if exists public.site_settings, public.audit_log, public.role_changes, public.favorites, public.news_views, public.newsletter, public.reports,
                     public.news_versions, public.authors, public.comments, public.news, public.profiles cascade;
drop trigger if exists on_auth_user_created on auth.users;
drop trigger if exists check_signup_age on auth.users;
drop function if exists public.hit_news(uuid), public.delete_my_account(), public.is_admin(), public.is_staff(), public.is_editor(),
                        public.my_role(), public.account_ok(), public.min_age(), public.handle_new_user(), public.check_signup_age(),
                        public.protect_profile_role(), public.comments_set_author(), public.news_track_changes(), public.news_clear_updated(),
                        public.news_set_creator(), public.public_profile(uuid), public.staff_profiles(), public.list_members(text),
                        public.set_member_role(uuid, text), public.confirm_age(date), public.log_account_event(text), public.security_overview(),
                        public.audit(text, text, text, text, jsonb), public.audit_news(), public.audit_comment_delete(), public.audit_report_delete(),
                        public.audit_authors(), public.audit_profile_role(), public.throttle_inserts(), public.site_locked(), public.site_status(),
                        public.set_lockdown(boolean, text), public.set_member_badges(uuid, text[]), public.audit_profile_badges(), public.news_set_editors(),
                        public.report_attachments_ok(jsonb), public.report_upload_ok() cascade;
-- Tabelas e funções das migrações 11 e 12
drop table if exists public.rss_items, public.rss_sources, public.captcha_passes, public.mfa_recoveries, public.ip_blocks, public.account_bans,
                     public.site_visits, public.follows, public.notifications, public.push_subscriptions, public.tags, public.badges, public.divisions cascade;
drop function if exists public.session_alive(), public.session_network_blocked(), public.session_trusted(), public.mask_ip(inet), public.email_proof_recent(),
                        public.my_sessions(), public.end_session(uuid), public.end_other_sessions(), public.mfa_recovery_status(), public.mfa_recovery_request(),
                        public.mfa_recovery_cancel(), public.mfa_recovery_complete(), public.admin_users(text, text, int, int), public.admin_user_detail(uuid),
                        public.can_moderate(uuid), public.ban_account(uuid, text, int), public.unban_account(bigint, text), public.block_network(text, int, uuid, text),
                        public.unblock_network(bigint, text), public.captcha_required(), public.captcha_grant(text, text), public.captcha_consume(),
                        public.site_appearance(), public.set_site_appearance(boolean, text, text, timestamptz, timestamptz), public.rss_sources_admin(),
                        public.rss_add_source(text, text, text), public.rss_review(uuid, boolean), public.rss_toggle(uuid, boolean), public.rss_remove(uuid),
                        public.rss_store(uuid, jsonb, text, text) cascade;
drop policy if exists "news-images: admin lista" on storage.objects;
drop policy if exists "news-images: admin envia" on storage.objects;
drop policy if exists "news-images: admin troca" on storage.objects;
drop policy if exists "news-images: admin apaga" on storage.objects;
drop policy if exists "report-files: conta envia" on storage.objects;
drop policy if exists "report-files: editor le" on storage.objects;
drop policy if exists "report-files: editor apaga" on storage.objects;
```

Esvazie e apague os buckets `news-images` e `report-files` em **Storage** (o SQL não apaga arquivos) e rode o `01_schema.sql` de novo.

## Limites conhecidos (versão acadêmica)

- Fotos de perfil (256 px): com a migração 20 vão para o bucket público `avatars` (pasta de cada conta) e o perfil guarda só o caminho; fotos antigas e projetos sem a 20 continuam com a data URL na tabela `profiles`. Notícias antigas com imagem em data URL continuam funcionando; novos envios vão para o Storage.
- O CAPTCHA do Supabase cobre login, cadastro e recuperação; comentários e denúncias têm CAPTCHA conferido no servidor (`/api/verify`, migração 12) **depois** de configurar os segredos do item 7 da seção Segurança. A newsletter continua só com limite por minuto no banco; os anexos de denúncia, 20 arquivos por conta a cada 10 minutos; o contador de leituras não tem limite.
- Todas as notícias publicadas ainda são baixadas de uma vez; as listas são paginadas na tela (18 por página nas editorias e tags). Notificações da Central e contas do painel são paginadas no servidor. Acima de poucas centenas de matérias, paginar também a carga das notícias.
- O bloqueio de rede (IP) atinge todos que compartilham o endereço (escolas, operadoras): use prazos curtos e como complemento do banimento.
- As integrações RSS são sincronizadas manualmente pelo painel (sem agendador).
- Histórico de leitura e favoritos de visitantes sem conta ficam só no navegador (favoritos vão para a conta no login).
- Imagem enviada e descartada antes de salvar a notícia fica órfã no bucket (dá para apagar em **Storage**).
