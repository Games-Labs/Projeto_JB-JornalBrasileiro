---
tags: [seguranca, riscos]
atualizado: 2026-12-05
---

# Vulnerabilidades conhecidas e riscos

Lista de **riscos e limitações observadas** (não são explorações demonstradas). Severidade é estimativa da auditoria; ✅ = confirmado lendo o código, ❓ = depende de ambiente.

## Já tratado (conforme código)
✅ RLS em todas as tabelas, privilégios por coluna, roles imutáveis pela API, comentários com autoria forçada, anexos validados por regex, formatos de imagem com `check`, CSP restritiva, formulários sensíveis sem `GET`, `esc()` em HTML dinâmico (`innerHTML` aparece 224 vezes nos scripts: toda inserção precisa continuar passando por `JB.util.esc`), `service_role` ausente do repositório.

## Riscos em aberto
| # | Risco | Sev. | Detalhe |
|---|---|---|---|
| 1 | **`docs/` e `supabase/` são servidos publicamente** | média | O Pages publica a raiz do repositório (`/`). `robots.txt` só pede para não indexar `/docs/`, `/supabase/`, `/functions/` — não bloqueia o acesso. Esta documentação (inclusive este arquivo) ficará acessível por URL se for commitada. Mitigações possíveis (não aplicadas): `_redirects` para 404 em `/docs/*` e `/supabase/*`, ou mover docs para fora da saída. |
| 2 | Contador de leituras e visitas sem limite | baixa | `hit_news`/`hit_site` anônimos e sem throttle (README admite) |
| 3 | CAPTCHA de comentários/denúncias depende de configuração; newsletter sem CAPTCHA | baixa | código pronto (migração 12 + `/api/verify`), exigido só depois dos segredos no Cloudflare e no Vault ([[CAPTCHA-Comentarios-e-Denuncias]]); limites de denúncia/newsletter continuam **globais** (150/10 min) |
| 4 | Idade autodeclarada | baixa | `confirm_age`/cadastro confiam na data digitada |
| 5 | Backoff de login só no cliente | baixa | `sessionStorage`; proteção real = rate limits do Supabase |
| 6 | `news` legível por `anon` com `created_by` e `editors` | baixa | expõe UUIDs de contas da equipe |
| 7 | `professor` lê tudo (`is_staff`) | **média** (auditoria de 05/12/2026) | rascunhos, agendadas e versões de todas as divisões visíveis ao professor, que também passa pelo bloqueio do site. Exige alguém de dentro com cargo e MFA. **Corrigido no código pela migração 16** (`is_newsroom()`), 🔲 aguardando aplicação |
| 8 | Denúncia "anônima" continua ligada à conta | **média** (auditoria de 05/12/2026) | o banco não obriga nome/e-mail vazios quando a denúncia é anônima, e o anexo guarda `owner_id` no Storage. **Corrigido no código pela migração 18** (check + gatilho `reports_protect`: nome/e-mail vazios, anexos sem dono e renomeados, hora cheia, passe do CAPTCHA apagado), 🔲 aguardando aplicação. Sobra: registros de acesso da plataforma e metadados internos de PDF (o formulário avisa) |
| 9 | Imagens órfãs em buckets | baixa | custo/privacidade (denúncia falha deixa arquivo) |
| 10 | `style-src 'unsafe-inline'`, `img-src https:` | baixa | CSP mais frouxa que o ideal |
| 11 | `execCommand`/contenteditable | baixa | API obsoleta; o serializador evita HTML colado, mas é superfície de regressão |
| 12 | supabase-js 2.45.4 defasado | baixa | **resolvido no código** em 05/12/2026: atualizado para a 2.120.0 (GHSA-8r88 deixa de existir); falta o teste com contas reais no site publicado ([[Supabase-JS-Versao]]) |
| 13 | Push: segredos `VAPID_PRIVATE_KEY`/`PUSH_HOOK_SECRET` | ✅ cadastrados e iguais ao Vault (06/12/2026) | se ausentes, `/api/push` devolve 503 (seguro); se vazados, qualquer um dispara push a aparelhos inscritos |
| 14 | `audit_log` sem retenção | baixa | crescimento indefinido |
| 15 | Recuperação do MFA pelo e-mail | **média** (auditoria de 05/12/2026) | quem controla **só o e-mail** (o código chega por e-mail e serve de login; a senha não é pedida) remove o MFA se o dono não reagir em 24 h. O aviso ao dono sai no sino e por push, **não por e-mail**. Antes esta linha dizia "senha **e** e-mail" ([[Divergencias-Docs-vs-Codigo]] #16) (aviso em todos os aparelhos; entrar com o app cancela). **Endurecido no código pela migração 17** (🔲 aguardando aplicação): pedido exige a **senha** (conferida no banco, 5 erros/h), é recusado com códigos de recuperação válidos e, para a **equipe**, precisa da aprovação de um admin; códigos de uso único com hash bcrypt. Sobra: leitor sem códigos com e-mail **e** senha tomados e dono ausente por 24 h ([[Recuperacao-MFA-por-Email]]) |
| 16 | `.gitignore` e `CLAUDE.md` ignorados pelo git | operacional | regras de projeto e ignore não são versionados ([[Divergencias-Docs-vs-Codigo]]) |
| 17 | Chaves **públicas** (anon, Turnstile site, VAPID pública) estão no repositório | informativo | por design; nunca commitar `service_role` ou segredos |
| 18 | Bloqueio de rede atinge terceiros | baixa | IP compartilhado (escola, CGNAT) e dinâmico; só admin, 1–90 dias, nunca admins ([[Moderacao-de-Contas]]) |
| 19 | JWT de sessão encerrada/banida continua válido para leituras até expirar | baixa | poderes de equipe e escritas caem na hora (`session_alive` em `my_role`); leituras públicas seguem até o token vencer (limite do Supabase) |
| 20 | `rss_store` chamável direto pela coordenação | baixa | itens inventados ficariam numa fonte aprovada; tudo é revalidado (texto puro, links http/https) e auditável |
| 21 | Conteúdo de terceiros na capa (RSS) | baixa | só título/resumo em texto e link externo com `noopener noreferrer nofollow`; responsabilidade indicada na capa |
| 22 | "Leaked password protection" desligada (Security Advisor, 04/12/2026) | baixa | ligar em Authentication → Sign In / Providers → Email (pode exigir plano Pro) |
| 23 | `frame-src 'self'` (05/12/2026) | baixa | o site pode emoldurar as próprias páginas (prévia da aba Aparência). Uma injeção de HTML conseguiria abrir uma página do JB num quadro, mas não de outro site; `frame-ancestors 'self'` continua impedindo terceiros de emoldurar o JB. O `sandbox` da prévia tem `allow-scripts allow-same-origin`, que não isola a página de si mesma: a garantia é o `src` fixo e a checagem de origem ([[CSP-e-Cabecalhos]]) |

## Pontos a revisar manualmente
- Políticas de Storage para `news-images` durante lockdown.
- Confirmar no painel Supabase: Advisors de segurança, rate limits, Redirect URLs, SMTP ([[Duvidas-Nao-Verificadas]]).
- Reexecutar a bateria de RLS descrita no README (não está versionada: [[Situacao-dos-Testes]]).

## Auditoria `SECURITY_TOOLS.md` (05/12/2026): o que foi feito com cada achado
Comparado com o código; nada foi aplicado em produção. "Decisão" = precisa da sua autorização ou muda produto/configuração.

| Achado | Situação |
|---|---|
| Médio 1: jornalista/professor gravam campos da coordenação | **`featured` (manchete) protegido no banco** pela migração 15 (`news_guard_featured`; valor ignorado sem erro, 🔲 não aplicada; ensaio em transação desfeita ok). Data, selos e autor **continuam livres** de propósito: o editor oferece esses campos a quem escreve. Mudança depois de "aprovada": a política só permite em rascunho/revisão/aprovada (publicada não). Travar mais = decisão |
| Médio 2: professor lê tudo | **feito (decisão de 05/12/2026)**: migração 16 com `is_newsroom()`; ✅ aplicada em 05/12/2026 junto com o deploy |
| Médio 3: MFA recuperável só com o e-mail | **feito (decisão de 05/12/2026)**: migração 17 (códigos de uso único com hash, senha no pedido, aprovação do admin para equipe, auditoria e avisos); ensaiada; 🔲 aplicar junto com o deploy. Aviso por **e-mail** ao dono não foi feito (o site não envia e-mails próprios; sino + push) |
| Médio 4: denúncia anônima ligada à conta | **feito (decisão de 05/12/2026)**: migração 18; ✅ aplicada em 05/12/2026 junto com o deploy |
| Médio 5: `/docs`, `/supabase`, `exemplosecret.env` publicados | **não alterado**: o repositório no GitHub é público, então esconder no site não protege nada. Continua valendo: nada sensível em `docs/` (risco 1) |
| Baixo: leitor de RSS sem prazo depois dos primeiros dados | **corrigido** em `functions/api/rss.js`: 8 s por etapa valendo até o fim do corpo e 15 s no total (teste com servidor lento, travado, grande, redirecionamento e endereço privado). Nomes de domínio que apontam para IP interno: o Cloudflare não deixa a Function abrir rede privada (❓ conferir) |
| Baixo: HSTS sem subdomínios | **não alterado**: `includeSubDomains` afetaria subdomínios de um domínio próprio futuro |
| Baixo: CSP mais frouxa que o ideal | sem mudança (cada fonte liberada tem uso; ver [[CSP-e-Cabecalhos]]) |
| Baixos de cargos (sessões dos admins visíveis à coordenação, último admin, desligar bloqueio do admin), tags de pautas não publicadas, limite global, segredos vazios no Vault, CAPTCHA que desliga sem segredo, `rss_store` sem auditoria | decisões de banco/produto, registradas em [[Pendencias-e-Debitos-Tecnicos]] |
| Supabase Auth (PKCE, reautenticação, cadastro que revela e-mail, senhas vazadas) e supabase-js 2.45.4 | **PKCE ligado no cliente** e **reautenticação tratada** (código por e-mail se o painel pedir; ligar "Secure password change" é configuração sua) em 05/12/2026; cadastro que revela e-mail e senhas vazadas continuam como configuração do painel; supabase-js atualizado para a 2.120.0 ([[Supabase-JS-Versao]]) |
| Falsos positivos (Semgrep, Gitleaks no `supabase.js`, CVE-2025-48370, admin de demonstração, chaves públicas) | conferidos, nada a fazer |
