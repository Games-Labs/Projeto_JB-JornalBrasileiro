---
tags: [funcionalidade, servicos]
estado: implementado
---

# Serviços: tempo, cotações, futebol, hoje na história

Páginas `tempo`, `cotacoes`, `futebol`, `hoje-na-historia` e faixa na capa (`services.js`). Todos mostram a hora da última atualização (`X-JB-Fetched`) e avisam quando usam cópia antiga. Tempo: cidade por nome, CEP, geolocalização aproximada (consentimento) e capitais. Cotações: 8 moedas + 5 criptos contra BRL e conversor. Futebol: 5 competições, com jogos, resultados e classificação (limitada pela chave de teste). Detalhes de fontes, TTL e regras: [[Servicos-Externos]].
**Riscos**: dependência de APIs gratuitas de terceiros (limites, mudança de formato); futebol com amostra reduzida.

**Dólar oficial (04/12/2026)**: `cotacoes.html` mostra a **PTAX do Banco Central** (compra e venda com 4 casas, data e hora da cotação; fim de semana/feriado = último dia útil) via `?src=ptax`, além das cotações comerciais da AwesomeAPI. Fonte fora do ar → cópia de reserva com aviso. Ver [[Servicos-Externos]].

**Cotações no Cloudflare (05/12/2026)**: não carregavam no site publicado (AwesomeAPI 429 e Banco Central 403 para os IPs do Cloudflare). Agora há fontes de reserva: moedas pela Currency API (referência diária, sem compra/venda separadas, aviso visível e crédito "Currency API (reserva)") e PTAX pela AwesomeAPI (`USD-BRLPTAX`). Para voltar à AwesomeAPI em tempo real, cadastrar `AWESOMEAPI_KEY` no Cloudflare ([[Segredos-e-Variaveis]]).
