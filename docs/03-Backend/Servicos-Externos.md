---
tags: [backend, servicos]
---

# Serviços externos (`JB.Ext`)

Código: `assets/js/storage.js` (`Ext`, `extDirect`, `EXT_TTL`, `LEAGUES`) + `assets/js/services.js` (383 l., widgets e páginas) + `functions/api/ext.js`.

| `src` | Fonte | TTL no edge |
|---|---|---|
| weather | Open-Meteo (previsão por lat/lon) | 15 min |
| capitals | Open-Meteo (12 capitais) | 15 min |
| geocode | Open-Meteo (busca de cidade) | 1 dia |
| cep | ViaCEP | 7 dias |
| rates | AwesomeAPI (13 pares contra BRL; chave opcional `AWESOMEAPI_KEY`) → reserva: Currency API (Fawaz Ahmed, jsDelivr/`currency-api.pages.dev`), referência diária; criptos pelo Mercado Bitcoin (tempo real) | 5 min |
| ptax | Banco Central (Olinda, `CotacaoDolarPeriodo`, últimos 10 dias, `$top=1`) → reserva: par `USD-BRLPTAX` da AwesomeAPI | 30 min |
| football / table / league | TheSportsDB (5 ligas permitidas) | 10 min / 1 h / 1 dia |
| history | Wikipédia (feed "neste dia") | 12 h |

## Regras ✅
- O navegador chama **só** `/api/ext`; a Function só aceita fontes/parâmetros da lista (nada de proxy aberto), valida números/CEP/`MM-DD`, limita resposta a 1,5 MB e timeout de 6 s por pedido; `X-JB-Fetched` indica a hora do dado.
- Fallback direto ao terceiro **somente** quando a Function não existe (file://, servidor sem Functions) — aí o IP do leitor chega ao serviço.
- `Ext.get` guarda cópia em `jb_ext` e entrega cópia velha se estiver offline.
- Localização: só com consentimento `location` (`Ext.locate` → `/api/local`); cidade escolhida salva em `jb_place` só com `preferences`.
- Imagens de terceiros (escudos, fotos) só com consentimento `external`.
- `sw.js` ignora `/api/`.
- Futebol usa a chave de teste pública `123` da TheSportsDB (amostra reduzida) salvo `THESPORTSDB_KEY` ([[Segredos-e-Variaveis]]).

Funcionalidade para o usuário: [[Servicos-Tempo-Cotacoes-Futebol]]. Consentimento: [[Cookies-LGPD]].

**Fontes de reserva (05/12/2026)** ✅: no Cloudflare as cotações não funcionavam — a AwesomeAPI responde **429** e o Banco Central (Olinda) **403** aos IPs compartilhados do Cloudflare, e como nunca houve resposta boa a cópia de reserva ficava vazia (`/api/ext?src=rates|ptax` → 502). Agora `ext.js` tenta uma reserva quando a fonte principal falha (`RESERVE`), já no formato da principal e com `_jb.source`:
- `rates` → Currency API (Fawaz Ahmed): valores diários das 13 moedas; as criptomoedas que o **Mercado Bitcoin** tem (BTC, ETH, LTC, XRP; não DOGE) vêm dele em tempo real, com compra/venda e máx./mín. (linha `src: 'mb'`). Nas moedas da Currency API: sem compra/venda separadas nem máx./mín. (a tela mostra "—"); a variação é contra a referência anterior publicada (até 3 dias antes, `_jb.prevDate`). A página avisa que é reserva e de que dia são os valores.
- `ptax` → `USD-BRLPTAX` da AwesomeAPI (a mesma PTAX do BC, crédito "via AwesomeAPI"). Sem `AWESOMEAPI_KEY` essa reserva também tende a receber 429.
- **`AWESOMEAPI_KEY`** (Secret no Cloudflare, cabeçalho `x-api-key`, fora da chave de cache) faz a AwesomeAPI voltar a ser a fonte das cotações. Chave inválida → 403 → reserva.
- Verificado em Node (AwesomeAPI e BC simulando 429/403, reservas reais) e **de dentro do Cloudflare** (worker temporário, colo GRU, 05/12/2026): AwesomeAPI 429 `QuotaExceeded`, Olinda e SGS 403, Currency API 200, Mercado Bitcoin 200 (CoinGecko 429 e Binance 403: descartados).

**Reserva (04/12/2026)**: toda fonte guarda a última resposta válida por 2 dias (`/__jb_ext_stale/…` no cache do Cloudflare) e a entrega com `X-JB-Stale` quando a fonte falha; datas da PTAX no fuso de Brasília (mesma regra em `storage.js`).
