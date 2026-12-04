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
| rates | AwesomeAPI (13 pares contra BRL) | 5 min |
| ptax | Banco Central (Olinda, `CotacaoDolarPeriodo`, últimos 10 dias, `$top=1`) | 30 min |
| football / table / league | TheSportsDB (5 ligas permitidas) | 10 min / 1 h / 1 dia |
| history | Wikipédia (feed "neste dia") | 12 h |

## Regras ✅
- O navegador chama **só** `/api/ext`; a Function só aceita fontes/parâmetros da lista (nada de proxy aberto), valida números/CEP/`MM-DD`, limita resposta a 1,5 MB e timeout de 8 s; `X-JB-Fetched` indica a hora do dado.
- Fallback direto ao terceiro **somente** quando a Function não existe (file://, servidor sem Functions) — aí o IP do leitor chega ao serviço.
- `Ext.get` guarda cópia em `jb_ext` e entrega cópia velha se estiver offline.
- Localização: só com consentimento `location` (`Ext.locate` → `/api/local`); cidade escolhida salva em `jb_place` só com `preferences`.
- Imagens de terceiros (escudos, fotos) só com consentimento `external`.
- `sw.js` ignora `/api/`.
- Futebol usa a chave de teste pública `123` da TheSportsDB (amostra reduzida) salvo `THESPORTSDB_KEY` ([[Segredos-e-Variaveis]]).

Funcionalidade para o usuário: [[Servicos-Tempo-Cotacoes-Futebol]]. Consentimento: [[Cookies-LGPD]].

**Reserva (04/12/2026)**: toda fonte guarda a última resposta válida por 2 dias (`/__jb_ext_stale/…` no cache do Cloudflare) e a entrega com `X-JB-Stale` quando a fonte falha; datas da PTAX no fuso de Brasília (mesma regra em `storage.js`).
