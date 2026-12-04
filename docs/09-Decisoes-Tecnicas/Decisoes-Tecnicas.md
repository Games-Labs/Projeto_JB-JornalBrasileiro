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
