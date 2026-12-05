---
tags: [decisoes]
---

# Decisões técnicas e justificativas

Fontes: comentários no código/SQL, README e `CLAUDE.md`. "Justificativa" aqui é a registrada nesses locais; não é opinião da auditoria.

| # | Decisão | Justificativa registrada | Onde |
|---|---|---|---|
| 1 | Front estático multipágina, sem build nem frameworks | Projeto acadêmico simples de publicar e avaliar | [[Arquitetura-Geral]] |
| 2 | Supabase (Postgres+Auth+Storage) como backend | Segurança no banco (RLS), sem servidor próprio | [[Politicas-RLS-e-Privilegios]] |
| 3 | Modo local de demonstração | Apresentar sem internet/`file://` | [[Modos-de-Execucao]] |
| 4 | Leituras síncronas de cache + escritas otimistas com rollback | UI rápida; falha vira toast e `jb:sync-error` | [[Camada-de-Dados-JB]] |
| 5 | Header/footer renderizados sem dados | Supabase lento deixava páginas em branco | [[Layout-Cabecalho-Rodape]] |
| 6 | `my_role()` exige idade + MFA | Equipe sem MFA não pode ter poder algum | [[Autenticacao-e-MFA]] |
| 7 | Políticas restritivas (`account_ok`, lockdown) separadas | Aplicam-se por cima das permissivas sem reescrevê-las | [[Politicas-RLS-e-Privilegios]] |
| 8 | Privilégios por coluna + triggers para campos sensíveis | `ALL` padrão do Supabase inclui TRUNCATE, que RLS não filtra | [[Tabelas]] |
| 9 | Admin só por SQL Editor | API nunca promove admin | [[Papeis-e-Permissoes]] |
| 10 | CSP sem inline, exceto script de tema por hash | Evitar flash de tema sem abrir XSS | [[CSP-e-Cabecalhos]] |
| 11 | `/api/ext` como proxy com allowlist e cache | IP do leitor não chega ao terceiro; evita estourar limites; CSP `connect-src` fechada | [[Servicos-Externos]] |
| 12 | Service worker rede-primeiro; `no-cache` em JS/CSS | Deploy nunca serve JS velho com HTML novo | [[PWA-Service-Worker]] |
| 13 | Corpo da matéria como array de strings com marcação simples | Sem mudança de coluna; renderização sempre escapada | [[Editor-e-Rich-Text]] |
| 14 | Vídeo só por ID + facade + `youtube-nocookie` | Privacidade e CSP | [[Texto-Rico-Midia-e-Graficos]] |
| 15 | Autores referenciados por nome | Simplicidade (sem FK); custo: nomes órfãos | [[Tabelas]] |
| 16 | Chave publishable no repositório | Pública por design; RLS protege | [[Segredos-e-Variaveis]] |
| 17 | Fontes self-hosted (Source Serif 4 / Inter) | Sem pedidos ao Google (privacidade/CSP) | [[CSS-Temas-e-Acessibilidade]] |
| 18 | `01_schema.sql` espelha todas as migrações | Instalação nova em um arquivo; migrações para projetos antigos | [[Migrations]] |
| 19 | `compat()` rebaixa colunas em erro 42703 | Site no ar mesmo se o deploy preceder a migração | [[Camada-de-Dados-JB]] |
| 20 | Divisões como dado (`divisions` + `JB.DIVISIONS`) | Nova divisão sem refatorar | [[JB-Educa]] |
| 21 | Documentação em Obsidian (`docs/`) com `CLAUDE.md` como índice | Conhecimento do projeto para sessões futuras | [[00-Indice]] |

## Decisões de 04/12/2026 (plano `Fixes.md`)
| # | Decisão | Por quê | Nota |
|---|---|---|---|
| 22 | Recuperação do MFA pelo e-mail com **espera de 24 h** e cancelamento ao entrar com o app | Recuperar sem admin, sem dar a quem roubou senha+e-mail acesso imediato | [[Recuperacao-MFA-por-Email]] |
| 23 | `my_role()` exige sessão viva, conta sem banimento e rede não bloqueada | Encerrar sessão/banir corta poderes na hora, sem esperar o JWT expirar | [[Funcoes-e-Triggers]] |
| 24 | Bloqueio de IP **só complemento**, só admin, 1–90 dias, nunca admins, IP da sessão (não cabeçalho) | IP é compartilhado e muda; o endereço gravado pelo Auth não é forjável pelo navegador | [[Moderacao-de-Contas]] |
| 25 | CAPTCHA de comentários/denúncias: Function confere o Turnstile e o banco consome uma **liberação** por envio | A chave secreta não pode ficar no navegador e o banco não fala com a Cloudflare; o insert continua direto pela API, mas só passa com a liberação | [[CAPTCHA-Comentarios-e-Denuncias]] |
| 26 | CAPTCHA só exigido quando o segredo existe no Vault | Implantar o código sem quebrar comentários antes da configuração | idem |
| 27 | RSS com aprovação do admin, sincronização manual e só texto + link | Conteúdo de terceiros sob controle editorial; nada de HTML externo; sem agendador no plano atual | [[Integracoes-RSS]] |
| 28 | Aparência sem HTML arbitrário: lista fixa de decorações (CSS) e mensagem só texto | Evitar XSS persistente pela configuração | [[Aparencia-do-Site]] |
| 29 | Paginação das matérias **no navegador** por enquanto; no servidor só notificações e contas | Não quebrar o contrato síncrono de `News.all()` usado em todo o site | [[Paginacao]] |
| 30 | Desligar o Web Analytics do Cloudflare em vez de liberar o beacon na CSP | CSP restrita; visitas já são contadas pelo site | [[CSP-e-Cabecalhos]] |
| 31 | Dólar oficial pela PTAX (uma consulta de 10 dias) + reserva de 2 dias por fonte | AwesomeAPI devolve 429 para IPs do Cloudflare; PTAX é a referência oficial | [[Servicos-Externos]] |
| 32 | Ids e classes nunca com nomes que bloqueadores de anúncio escondem (`adv-*`, `ad-box`, `sponsor`, `banner-ad`…); conferir contra as regras genéricas `##` do EasyList | A busca avançada (`#adv-box`) sumia em navegadores com bloqueador (regra `###adv-box` do EasyList, usada também pelo Anti-Banner de antivírus); renomeada para `#busca-avancada` | [[Busca-e-Listagens]] |

## Decisões de 05/12/2026 (redesign aprovado pelo responsável) — commit `5fdc1a8`
| # | Decisão | Por quê | Nota |
|---|---|---|---|
| 33 | Capa com manchete de foto sangrada (texto sobre a imagem só quando a matéria tem **foto própria**, `util.hasPhoto`), chamadas secundárias e linha do tempo "Últimas publicações" | Hierarquia clara; a imagem genérica da editoria não sustenta uma manchete, então sem foto a manchete é tipográfica | [[Paginas-e-Navegacao]] |
| 34 | Editorias em caixa normal e cartões de notícia sem caixa nem borda, em todo o portal, com espaço vertical maior entre linhas de cartões | Leitura mais editorial; o espaço substitui a borda para as notícias não virarem um bloco contínuo; a cor da editoria continua identificando | [[CSS-Temas-e-Acessibilidade]] |
| 35 | Decoração sazonal como cordão de lâmpadas em HTML (`JB.ui.garland`) + CSS (máscara SVG em `data:`), sem imagens nem bibliotecas | Cabe na CSP (`img-src data:`), escala em qualquer largura e respeita movimento reduzido, alto contraste e impressão | [[Aparencia-do-Site]] |
| 36 | Prévia da aba Aparência = a **capa real** num `<iframe>` (`data-jb-preview`, `sandbox="allow-scripts allow-same-origin"`, `src` fixo, checagem de origem); a página no modo prévia não conta visita, não mostra aviso de cookies nem registra o service worker | Mostrar o resultado de verdade antes de salvar, sem efeitos colaterais | [[Aparencia-do-Site]] |
| 37 | `'self'` **só** em `frame-src`; `frame-ancestors 'self'` e `X-Frame-Options` intactos | A prévia precisa emoldurar a própria capa; ninguém de fora passa a emoldurar o JB | [[CSP-e-Cabecalhos]] |

## Decisões de 05/12/2026 (segundo `Fixes.md`)
| # | Decisão | Por quê | Nota |
|---|---|---|---|
| 38 | Cor da mensagem no topo por **paleta fixa** de 5 pares fundo/texto (nome guardado no banco), não cor livre | contraste garantido nos 3 temas e nenhum CSS arbitrário vindo do banco | [[Aparencia-do-Site]] |
| 39 | Login e cadastro numa página com abas; `cadastro.html` fica como redirecionamento | links, favoritos e Redirect URLs do Supabase continuam valendo; nenhuma rota removida | [[Cadastro-e-Login]] |
| 40 | Botão do Google mostrado pela memória da última visita (`jb_auth_info`), sempre reconferido | aparece na hora sem pular a checagem; se o provedor sair, o botão some | [[Cadastro-e-Login]] |
| 41 | Capa preenche vazios com conteúdo real (texto da matéria, chamadas da mesma editoria, linha fina), nunca com altura fixa | pedido do `Fixes.md`; altura fixa cortaria texto em outras larguras | [[CSS-Temas-e-Acessibilidade]] |
| 42 | Card de futebol limitado a 3 jogos | com 4, o card ficava ~150 px mais alto que os vizinhos | [[Servicos-Tempo-Cotacoes-Futebol]] |
| 43 | Manchete protegida no banco por gatilho que **ignora** o valor (sem erro); data/selos/autor seguem livres | o editor não quebra para o jornalista; os outros campos o próprio editor oferece a quem escreve | [[Vulnerabilidades-e-Riscos]] |
| 44 | Não esconder `/docs` e `/supabase` no site nem ligar `includeSubDomains` no HSTS | o repositório é público (esconder não protege); subdomínios de um domínio futuro | [[Vulnerabilidades-e-Riscos]] |
| 45 | Professor restrito por `is_newsroom()` nas políticas de **leitura** e do lockdown, sem mexer em `is_staff()` | `is_staff()` continua valendo para o que é da equipe toda (imagens, tags, editor); trocar as políticas uma a uma evita quebrar o editor do professor | [[Papeis-e-Permissoes]] |
| 46 | Códigos de recuperação do MFA gerados **no banco** (`gen_random_bytes`), 10 × 50 bits, guardados com **bcrypt** e mostrados uma vez | o texto puro nunca é gravado; bcrypt atrasa força bruta se a tabela vazar; o banco é o único lugar com acesso a `auth.mfa_factors` | [[Recuperacao-MFA-por-Email]] |
| 47 | Recuperação por e-mail exige a **senha** conferida no banco (hash do Supabase Auth) e **aprovação de admin** para equipe; é recusada se há códigos válidos | o e-mail sozinho virava um segundo login que contornava o MFA; senha + 24 h + aprovação torna o atalho caro, sem tirar a saída de quem perdeu tudo | [[Recuperacao-MFA-por-Email]] |
| 48 | Anonimato da denúncia imposto por **gatilho** no banco (nome/e-mail, nome dos arquivos, dono no Storage, hora cheia, passe do CAPTCHA) | o cliente podia mandar o que quisesse; a conta continua obrigatória (anti-abuso), mas a denúncia não guarda o elo | [[Denuncias]] |
| 49 | **PKCE** no cliente, com a sessão de recuperação reconhecida pelo *code verifier* lido antes da troca | tokens fora da URL; o supabase-js 2.45.4 avisa `SIGNED_IN` no retorno da recuperação e a correção só vem na 2.104.1 | [[Autenticacao-e-MFA]] |
| 50 | Reautenticação tratada no cliente, mas ligar "Secure password change" fica para o painel; **não** ligar "exigir senha atual" no servidor | a troca de senha já confere a senha atual com login novo; exigir a senha atual no servidor quebraria a recuperação de senha | [[Autenticacao-e-MFA]] |
| 51 | supabase-js mantido na 2.45.4 (substituída pela 52) | só um aviso baixo, em métodos de admin que o site não usa; atualização sem teste com contas reais arrisca login/MFA | [[Supabase-JS-Versao]] |
| 52 | supabase-js atualizado para a 2.120.0 junto com o deploy das migrações 16–18, com cópia da 2.45.4 para voltar | pedido do responsável; a regressão automática passou e o teste com contas reais já estava previsto para depois da publicação | [[Supabase-JS-Versao]] |
