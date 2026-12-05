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
