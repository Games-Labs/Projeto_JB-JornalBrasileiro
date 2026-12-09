---
tags: [testes]
---

# Situação dos testes

## O que existe no repositório
**Nada executável**: sem `package.json`, sem runner, sem arquivos `test*/spec*`, sem lint, sem CI (`.github/` ausente). Confirmado com `git ls-files`.

## O que o README relata (❓ não reproduzível daqui)
Testes de unidade do texto formatado/YouTube/gráficos (60), modo local no Chrome headless (102), Supabase real com CSP, simulador `wrangler pages dev` (42), 52+15+44+25+45 checagens de RLS/hierarquia em transações revertidas, e verificação de sintaxe com `node --check`. Os scripts que produziram esses resultados **não estão versionados**.

## Lacunas
- RLS/triggers sem suíte repetível (migrações novas podem regredir permissões).
- Sem testes de `util.bodyHTML`/`texToMathML` (superfície de XSS e parser próprio).
- Sem testes das Functions (`ext.js` validação, `push.js` criptografia).
- Sem teste da entrega real de e-mail de recuperação.
- Painel logado com contas reais de coordenador/jornalista: README diz "ainda não testado" (nov/2026; ❓ se mudou).
- Sem teste de acessibilidade formal.

## Recomendações
Versionar uma pasta de testes (ex.: scripts SQL de RLS e testes Node para `storage.js` utils) — ver [[Pendencias-e-Debitos-Tecnicos]]. Roteiro manual mínimo: [[Checklist-de-Verificacao-Manual]].

## Rodada de 04/12/2026 (Fixes.md e migração 12) — scripts no scratchpad, não versionados
| O quê | Como | Resultado |
|---|---|---|
| Migração 12 (RLS, permissões, fluxos de ban, rede, recuperação, CAPTCHA, aparência, RSS) | SQL em transação revertida no projeto real, trocando `role`/`request.jwt.claims` (lockdown desligado só dentro da transação) | 76/76; nada persistiu; depois aplicada |
| API pública depois da 12 | `curl` com a chave anon | `site_status`/`rss_items` 200; `admin_users` e `rss_sources.url` recusados (42501) |
| `functions/api/verify.js` e `rss.js` | Node 24 com `fetch` simulado + feeds reais (Agência Brasil, g1, NASA) | 25/25 |
| `functions/api/ext.js` (PTAX, reserva com 429) | Node com cache simulado e PTAX real | 6/6 |
| Modo local (`file://`) | Chrome headless (CDP): logout/sino; aparência (HTML recusado, agenda, prévia, Educa oculto, decoração escapada, movimento reduzido, alto contraste, tema escuro); contas (lista, detalhe, sem auto-banimento); RSS; paginação (editoria, tag, arquivo, painel); CAPTCHA no comentário e na denúncia | 49/49 + logout 100% |
| Modo Supabase sem login | Chrome headless contra servidor estático que aplica o `_headers` | 10 páginas sem erro de JS/CSP e sem rolagem horizontal |
| Larguras | 320, 390 e 1500 px nas páginas novas e alteradas | sem rolagem horizontal |

**Não testado** (precisa de conta real ou do site publicado): fluxos logados no Supabase (dispositivos, recuperação por e-mail com o template, banir/desbanir pela tela, aprovar e sincronizar RSS pelo Cloudflare, CAPTCHA exigido com os segredos); entrega real de push depois de cadastrar os segredos no Cloudflare; 1920 px.

## Regressão visual do redesign (05/12/2026) — scripts no scratchpad, não versionados
Comparação de **estilos computados** antes × depois: cópia do site em modo local (dados fixos), rede bloqueada (`--host-resolver-rules`), uma sonda injetada só na cópia mede ~70 propriedades (e `::before`/`::after`) de todos os elementos em 4 temas (claro, escuro, alto contraste, alto contraste escuro), em 27 páginas (inclusive painel logado com a conta de demonstração) e 7 larguras (1920, 1500, 1440, 1024, 768, 390, 320). Larguras de celular rodam dentro de um `iframe` da largura certa (a janela do Chrome headless não fica abaixo de ~500 px; por isso as capturas "390 px" antigas mostravam a página cortada). A sonda conclui animações e transições antes de medir e aponta o elemento que causa rolagem horizontal.
| Etapa | Resultado |
|---|---|
| Ruído (duas rodadas iguais) | 0 diferenças (o gráfico de visitas do painel é ignorado: o modo local conta visitas a cada abertura) |
| P1: reorganização + tokens | 0 diferenças, salvo a correção intencional do filete do Educa no alto contraste; hover dos botões conferido nos 4 temas e no Educa |
| P2: superfície base | 0 diferenças (passo isolado) |
| P2: cabeçalho, rótulos, transições, raios, `select` | só as mudanças planejadas; nenhuma rolagem horizontal (antes: Educa em 1440 px, painel Matérias e Segurança em 320 px); 1400/1440/1599 px com e sem login |
**Não medido**: estados de foco/hover além das variáveis dos botões; impressão; modo Supabase (o CSS é o mesmo).

### Entrega 1 do redesign: capa (05/12/2026)
Mesma comparação de estilos computados (27 páginas × 7 larguras × 4 temas) contra o estado da P2: diferenças só na capa, nos cartões de notícia (Notícias, editorias, tag, Opinião, Investigação, Ao vivo, Futebol, JB Educa, Central e a prévia do cartão no editor) e nos rótulos de editoria. Sem rolagem horizontal (a primeira versão, com espaço horizontal maior entre cartões, passava 4 px da tela em 320 a 1024 px e foi corrigida). Manchete sem foto testada trocando a imagem da manchete no modo local (computador e celular). Capturas de antes e depois em `docs/Temporario/capturas/entrega-1-capa/` (privado).

### Entrega 2 do redesign: temas sazonais (05/12/2026)
Sem decoração: 189 capturas iguais à entrega 1, salvo o texto de ajuda novo na aba Aparência. Com o Natal ligado: 182 capturas (todas as páginas menos a 404, que no modo arquivo não roda com parâmetro) sem rolagem horizontal, dois cordões por página. As seis datas capturadas no claro e no escuro, a 1440, 768, 390 e 320 px; alto contraste sem cordão. Animação conferida no Chrome: roda com movimento normal e fica `none` com `prefers-reduced-motion` e com `data-motion="reduce"`. Capturas em `docs/Temporario/capturas/entrega-2-temas/` (privado).

### Entrega 3 do redesign: aba Aparência (05/12/2026)
- Comparação completa (189 capturas): só a página Aparência mudou; sem rolagem horizontal em 1920 a 320 px.
- Teste funcional no modo local (conta de demonstração, 23 checagens): rádios e cartões, prévia montada, Natal na prévia (2 cordões), selo de situação, aviso de não salvo, período sugerido (01/12 00:00 a 06/01 23:59), mensagem escapada na prévia, prévia escura e celular, Educa oculto na prévia, painel sem decoração, `<`/`>` recusados, desfazer, salvar, prévia não conta visita, restaurar o padrão. Achou e corrigiu: "Nenhum" não era marcado ao restaurar/desfazer.
- CSP: servidor local (127.0.0.1) aplicando o `_headers`. Com a CSP atual a prévia é bloqueada (quadro escondido e aviso; resto funciona); com `frame-src 'self'` as 23 checagens passam.
- Observação de método: no Chrome headless as transições de CSS ficam paradas no primeiro quadro dentro de páginas sem pintura; as capturas finalizam as transições antes de fotografar (senão os botões aparecem com o estado anterior).

### CSP com `frame-src 'self'` no simulador do Cloudflare (05/12/2026)
- `npx wrangler pages dev` (aplica `_headers` e `functions/`) em duas cópias no scratchpad: modo Supabase (só leitura) e modo local.
- Cabeçalho servido com `frame-src 'self' https://challenges.cloudflare.com https://www.youtube-nocookie.com` e `frame-ancestors 'self'`.
- Prévia (com `sandbox`) no computador e no celular, claro e escuro; 23 checagens da aba passam (salvar, desfazer, restaurar no modo local).
- Player `youtube-nocookie.com/embed/…` carregou sem violação de CSP; Turnstile carregou script e quadro no login sem violação, mas não completa fora do domínio publicado (chave do site).
- Em `http://127.0.0.1`, `upgrade-insecure-requests` converte o pedido do quadro para `https` e o simulador não tem https: o teste da prévia usou cópia do `_headers` sem essa diretiva (o arquivo do projeto continua com ela). O antivírus da máquina injeta script nas páginas `http` locais e quebra o simulador em `https`.
- Comparação final: 189 capturas, sem rolagem horizontal; só diferenças esperadas.
- Pendente no site publicado: prévia com conta real de administrador, Turnstile completando e vídeo tocando.

## Rodada do segundo `Fixes.md` (05/12/2026) — scripts no scratchpad, não versionados
Chrome headless via CDP contra servidor local que aplica o `_headers` (CSP real) e roda `/api/ext` de verdade; modo Supabase (leitura do banco publicado) e modo local (cópia com `COLE_AQUI`).
| O quê | Resultado |
|---|---|
| Crédito de edição | adicionar (botão e Enter), duplicado recusado, remover, salvar, recarregar, linha "Edição:" na matéria ✅ |
| Selo "Vídeo" na manchete | claro, escuro e alto contraste, capturas; os outros selos iguais ✅ |
| Capa (3.1–3.5) | 1920/1500/1200/1024/768/390/320 px, resumos reais, sem rolagem horizontal; recálculo no resize ✅ |
| Cards de cotações e futebol | claro/escuro/390; dados reais pela `/api/ext`; falha total (TheSportsDB 429) mostra o aviso com "Tentar de novo" ✅ |
| Aparência (cor da mensagem, cordão abaixo do cabeçalho) | salvar/recarregar/prévia no modo local; claro/escuro/alto contraste em 1500 e 390; contraste das 5 cores ≥ 6,5:1 (script) ✅. Modo Supabase só com a cor padrão (migração 14 não aplicada) |
| Login/cadastro numa página | abas, teclado, foco, erro limpo ao trocar, cadastro local → `next`, `next` de matéria, 6 `next` maliciosos ignorados, `cadastro.html` redireciona, 390/320 sem rolagem; modo Supabase: sem violação de CSP, só o erro esperado do Turnstile fora do domínio (110200) ✅ |
| Tempos (modo Supabase, servidor local) | Turnstile `api.js` começa em ~20 ms (antes ~170 ms); widget ~250 ms (antes ~470 ms); botão do Google ~0,16 s na volta (antes 0,4–1,1 s) |
| `functions/api/rss.js` em Node | normal, corpo lento (aborta em 8 s), grande, redirecionamento, redirecionamento privado, servidor travado, localhost e 10.x ✅ |
| Migrações 14 e 15 | ensaio no banco publicado dentro de `DO` que termina em `raise exception` (tudo desfeito; conferido depois que nada ficou): assinatura nova e antiga removida, grants, cor fora da paleta recusada, cor só dentro da agenda, sem cargo recusado, gatilho criado; lógica do gatilho como `authenticated` sem cargo (insert vira false, update mantém) e como dono (passa) ✅ |
| Varredura de console e rolagem | 22 páginas públicas (modo Supabase) e 10 de conta/painel (modo local, admin), 390 e 1500 px: achou 2 problemas **pré-existentes** (confirmados contra o `HEAD`), ambos corrigidos — erro no `educa.html` com o Educa oculto e 46 px de rolagem em `cotacoes.html` |
**Não testado**: Turnstile completando o desafio e Google no domínio publicado; migrações 14/15 aplicadas de verdade; card de futebol com várias competições ao mesmo tempo (a chave pública responde 429 depois de poucas rodadas; o caminho com dados foi testado pela `/api/ext` local depois que o limite passou, com a resposta que a API deu naquele momento).

## Rodada de 05/12/2026 (professor, MFA, denúncias, PKCE) — scripts no scratchpad, não versionados
| O quê | Como | Resultado |
|---|---|---|
| Migrações 14 e 15 | aplicadas em produção depois do ensaio; conferência só leitura | valores mantidos, assinatura antiga removida, gatilho presente ✅ |
| Migrações 16, 17 e 18 juntas | um `DO` no projeto real que cria as 3, usuários fictícios (professor, jornalista, leitor, admin) e termina em `raise exception` (tudo desfeito; conferido depois: sem tabela, função, gatilho nem usuários de teste) | professor: 0 rascunho do jornal, 1 do Educa, 0 visitas; jornalista vê os dois e as visitas; lockdown: professor só Educa, 0 comentários; anon 0. Códigos: 10, formato, bcrypt, nenhum texto puro, aal1 recusado, errado/certo (maiúsculas), fatores e códigos apagados, auditoria, bloqueio na 6ª tentativa. Recuperação: recusada com códigos válidos, senha errada `{error:'senha'}`, jornalista exige aprovação, não conclui sem aprovação nem antes de 24 h, não-admin não decide, admin aprova, conclui; leitor sem prova de e-mail recusado, leitor sem aprovação. Denúncias: anexo de outra conta recusado; anônima com nome/e-mail vazios, `anexo-1.pdf`, hora cheia, dono do arquivo nulo, passe do CAPTCHA apagado, check recusa nome ✅ |
| Modo local (professor, denúncia anônima, painel) | Chrome headless, `t-local17.mjs` | professor: rascunho do jornal some, Educa fica, menu e página de audiência fechados, quadro de visitas oculto; anônima com `anexo-N`, hora cheia; painel com "Identificadas (1)"/"Anônimas (1)", "15 minutos"; campo do código do e-mail no perfil; troca de senha local ok ✅ |
| PKCE e tela de segurança (modo Supabase) | `t-sb17.mjs` contra cópia do site com uma conta **simulada** em script de teste | `login.html?code=` sem verifier: "E-mail confirmado…" e `code` some da URL; `redefinir-senha.html?code=` sem verifier: "Abra o link no mesmo navegador"; com verifier de recuperação e código falso: o supabase-js tenta a troca (`grant_type=pkce`) e a tela diz "Link expirado"; códigos (gerar, 10, copiar/baixar/"Já guardei", confirmação ao regerar, 390 px sem rolagem); usar código (formato, errado, certo → tela de ativar app); recuperação por e-mail com senha errada/certa e "Aguardando a aprovação" ✅ |
| Regressão | varredura de console/CSP/rolagem: 22 páginas públicas (Supabase) + 15 de conta/painel (local, admin) em 390 e 1500 px; `t-auth.mjs` (login/cadastro/`next`); `t-credit.mjs` (editor em `file://`) | tudo limpo ✅ |
**Não testado**: nada disso com **contas reais** (códigos de verdade, e-mail de reautenticação, link PKCE do e-mail real, aprovação de um admin real). (Migrações 16–18 aplicadas em 05/12/2026.)

## supabase-js 2.120.0 (05/12/2026)
| Teste | Como | Resultado |
|---|---|---|
| Varredura pública com o banco real | `sweep.mjs` (22 páginas, 390 e 1500 px) | 44/44 sem erro de console, CSP ou rolagem |
| Varredura de conta/painel | `sweep.mjs` no modo local, admin (14 páginas) | 28/28 |
| Console sem filtro | `t-lib.mjs` (7 páginas, banco real) | só o aviso do Turnstile 110200 (domínio `127.0.0.1` não autorizado, de sempre) |
| PKCE e Segurança | `t-sb18.mjs` (o `t-sb17` + verifier por pedido com `?sb_flow_id` e marca `/recovery`) | mesmos resultados de antes; formato novo vai para "Link expirado" com a troca tentada e o verifier apagado |
| Google | botão aparece (provedor ligado); clique chega ao Google; URL gerada com `code_challenge` S256 | ok |
| Regressão local | `t-auth.mjs`, `t-local17.mjs`, `t-credit.mjs` | ok |

**Não testado**: login real, MFA real, troca/recuperação de senha real, upload real com a versão nova (precisa de contas; ver [[Checklist-de-Verificacao-Manual]]).

## Depois do deploy de `600fe9d` e das migrações 16–18 (05/12/2026)
- Arquivos servidos em `jornalbrasileiro.pages.dev` conferidos com o commit (supabase-js, `supabase-backend.js`, `seguranca.js`, `admin.js`, `auth.js`, `layout.js`, `storage.js`, `style.css`).
- Banco: função, tabela, colunas, gatilho e check novos presentes; `anon` sem acesso às funções/tabela novas; Security Advisor só com os avisos intencionais.
- Varredura no site publicado: 44/44 limpas, ignorando dois scripts externos bloqueados pela CSP: o do antivírus da máquina de teste (Kaspersky) e o `beacon.min.js` do **Cloudflare Web Analytics**, que o Cloudflare está injetando (ver [[Cloudflare-Pages-e-Deploy]] e o `DEPLOY.md`: deixar desligado).
- Falta: o checklist com contas reais ([[Checklist-de-Verificacao-Manual]]).

## Diagnóstico de CAPTCHA e push no site publicado (06/12/2026)
- **CAPTCHA**: logs do Supabase mostraram `captcha_grant` com 403 `sem permissão` em todas as tentativas e `captcha_passes` vazio. Ensaio revertido em `DO` (role `authenticated` + `request.jwt.claims`): com o segredo do Vault a liberação sai, com outro valor dá `sem permissão`, ou seja, o defeito estava no valor do Cloudflare. Depois de igualar os dois lados e publicar de novo, comentário real com passe concedido e usado (02:03 UTC).
- **Push**: `net.http_post` para `/api/push` com o segredo do Vault e sem aparelhos → 200 `{"sent":0}`; com os 2 aparelhos inscritos (contas da equipe) → `sent: 2`, e o usuário confirmou que a notificação chegou com o site fechado.
- `node --check` em `supabase-backend.js` e `functions/api/verify.js` (mensagem `config`). A resposta `config` em si **não** foi exercitada no site publicado.
