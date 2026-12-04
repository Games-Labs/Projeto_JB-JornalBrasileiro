---
tags: [seguranca, riscos]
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
| 7 | `professor` lê tudo (`is_staff`) | baixa | rascunhos de outras divisões visíveis a professor |
| 8 | Anexo de denúncia revela `owner_id` à coordenação | baixa | denúncia "anônima" não é anônima para o Storage |
| 9 | Imagens órfãs em buckets | baixa | custo/privacidade (denúncia falha deixa arquivo) |
| 10 | `style-src 'unsafe-inline'`, `img-src https:` | baixa | CSP mais frouxa que o ideal |
| 11 | `execCommand`/contenteditable | baixa | API obsoleta; o serializador evita HTML colado, mas é superfície de regressão |
| 12 | supabase-js 2.45.4 defasado | baixa | atualizar com teste completo |
| 13 | Push: segredos `VAPID_PRIVATE_KEY`/`PUSH_HOOK_SECRET` | ❓ | se ausentes, `/api/push` devolve 503 (seguro); se vazados, qualquer um dispara push a aparelhos inscritos |
| 14 | `audit_log` sem retenção | baixa | crescimento indefinido |
| 15 | Recuperação do MFA pelo e-mail | baixa | quem tem senha **e** e-mail remove o MFA se o dono não reagir em 24 h (aviso em todos os aparelhos; entrar com o app cancela). Sem códigos offline ([[Recuperacao-MFA-por-Email]]) |
| 16 | `.gitignore` e `CLAUDE.md` ignorados pelo git | operacional | regras de projeto e ignore não são versionados ([[Divergencias-Docs-vs-Codigo]]) |
| 17 | Chaves **públicas** (anon, Turnstile site, VAPID pública) estão no repositório | informativo | por design; nunca commitar `service_role` ou segredos |
| 18 | Bloqueio de rede atinge terceiros | baixa | IP compartilhado (escola, CGNAT) e dinâmico; só admin, 1–90 dias, nunca admins ([[Moderacao-de-Contas]]) |
| 19 | JWT de sessão encerrada/banida continua válido para leituras até expirar | baixa | poderes de equipe e escritas caem na hora (`session_alive` em `my_role`); leituras públicas seguem até o token vencer (limite do Supabase) |
| 20 | `rss_store` chamável direto pela coordenação | baixa | itens inventados ficariam numa fonte aprovada; tudo é revalidado (texto puro, links http/https) e auditável |
| 21 | Conteúdo de terceiros na capa (RSS) | baixa | só título/resumo em texto e link externo com `noopener noreferrer nofollow`; responsabilidade indicada na capa |
| 22 | "Leaked password protection" desligada (Security Advisor, 04/12/2026) | baixa | ligar em Authentication → Sign In / Providers → Email (pode exigir plano Pro) |

## Pontos a revisar manualmente
- Políticas de Storage para `news-images` durante lockdown.
- Confirmar no painel Supabase: Advisors de segurança, rate limits, Redirect URLs, SMTP ([[Duvidas-Nao-Verificadas]]).
- Reexecutar a bateria de RLS descrita no README (não está versionada: [[Situacao-dos-Testes]]).
