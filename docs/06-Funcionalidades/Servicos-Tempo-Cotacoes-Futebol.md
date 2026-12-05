---
tags: [funcionalidade, servicos]
estado: implementado
---

# Serviços: tempo, cotações, futebol, hoje na história

Páginas `tempo`, `cotacoes`, `futebol`, `hoje-na-historia` e faixa na capa (`services.js`). Todos mostram a hora da última atualização (`X-JB-Fetched`) e avisam quando usam cópia antiga. Tempo: cidade por nome, CEP, geolocalização aproximada (consentimento) e capitais. Cotações: 8 moedas + 5 criptos contra BRL e conversor. Futebol: 5 competições, com jogos, resultados e classificação (limitada pela chave de teste). Detalhes de fontes, TTL e regras: [[Servicos-Externos]].
**Riscos**: dependência de APIs gratuitas de terceiros (limites, mudança de formato); futebol com amostra reduzida.

**Dólar oficial (04/12/2026)**: `cotacoes.html` mostra a **PTAX do Banco Central** (compra e venda com 4 casas, data e hora da cotação; fim de semana/feriado = último dia útil) via `?src=ptax`, além das cotações comerciais da AwesomeAPI. Fonte fora do ar → cópia de reserva com aviso. Ver [[Servicos-Externos]].

**Cards da capa (05/12/2026)**:
- **Cotações**: Dólar, Euro, Bitcoin e **Dogecoin** (o par `DOGE-BRL` já vinha da AwesomeAPI e da reserva), cada linha com o código (USD, EUR…), mais espaço entre as linhas (`.rates-mini li` 9 px). O Euro já aparecia; a linha some se a fonte não trouxer a moeda.
- **Futebol** (título "Futebol", antes "Brasileirão"): busca próximos jogos e últimos resultados das **5 competições** (Série A, Série B, Copa do Brasil, Libertadores, Sul-Americana; 10 consultas, todas em cache de 10 min na Function), junta sem repetir partida (`idEvent`), põe o nome da competição em cada jogo (`.match-league`, token `--fut-text` com variantes) e mostra **1 próximo jogo + 2 últimos resultados** (ou 3 resultados), em blocos "Próximo jogo"/"Últimos resultados". Jogo de "próximos" que já tem placar conta como resultado. Só o que a API devolveu; competição que falhou fica de fora; todas falharam = aviso com "Tentar de novo"; nenhuma partida = "Sem jogos recentes das competições acompanhadas". A chave pública da TheSportsDB devolve ~1 jogo por competição e responde 429 se pedir muito (visto nos testes: o card mostrou o aviso de falha corretamente). Mais de 3 jogos deixava o card ~150 px mais alto que os vizinhos.

**Cotações no Cloudflare (05/12/2026)**: não carregavam no site publicado (AwesomeAPI 429 e Banco Central 403 para os IPs do Cloudflare). Agora há fontes de reserva: moedas pela Currency API (referência diária, sem compra/venda separadas, aviso visível e crédito "Currency API (reserva)") e PTAX pela AwesomeAPI (`USD-BRLPTAX`). Para voltar à AwesomeAPI em tempo real, cadastrar `AWESOMEAPI_KEY` no Cloudflare ([[Segredos-e-Variaveis]]).
