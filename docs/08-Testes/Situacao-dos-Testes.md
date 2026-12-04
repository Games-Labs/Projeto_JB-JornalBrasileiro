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
