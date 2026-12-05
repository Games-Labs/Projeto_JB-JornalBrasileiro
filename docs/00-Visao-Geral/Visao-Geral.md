---
tags: [visao-geral]
---

# Visão geral

**Jornal Brasileiro (JB)** é um portal de notícias acadêmico ("Webjornalismo Informativo e Investigativo"). Responsável: Mathias Silva Cunha; desenvolvimento: GamesYutuber. Licença: PolyForm Noncommercial 1.0.0 (`LICENSE`). O conteúdo de exemplo é fictício.

## Escopo (confirmado no código)
- Front-end **multi-página** estático: HTML5, CSS3, JavaScript nativo (sem build, sem gerenciador de pacotes, sem lint, sem testes automatizados no repositório). Ver [[Arquitetura-Geral]].
- Bootstrap 5.3.3 e supabase-js 2.120.0 (UMD) copiados em `assets/vendor/`; fontes Source Serif 4 e Inter em `assets/fonts/` (sem Google Fonts).
- Produção: **Supabase** (Postgres + Auth + Storage) e **Cloudflare Pages** (+ Pages Functions). Ver [[Cloudflare-Pages-e-Deploy]] e [[Supabase-Projeto-e-Configuracao]].
- Modo de demonstração local (localStorage) quando `assets/js/config.js` tem `COLE_AQUI`. Ver [[Modos-de-Execucao]].

## Divisões editoriais
| Divisão | Slug | Conteúdo |
|---|---|---|
| Jornal Brasileiro | `jb` | 12 editorias, 8 tipos de conteúdo (notícia, reportagem, análise, opinião, editorial, entrevista, checagem, ao vivo) |
| JB Educa | `educa` | 7 disciplinas, tipos `aula` e `exercicios`, fórmulas e exercícios com resposta escondida. Ver [[JB-Educa]] |

## Público e papéis
Visitante, leitor (16+), professor, jornalista, coordenador, administrador. Ver [[Papeis-e-Permissoes]].

## Funcionalidades (resumo; detalhes em 06-Funcionalidades)
Fluxo editorial com versões e agendamento ([[Fluxo-Editorial]]), ao vivo/checagem/investigação ([[Tipos-de-Conteudo]]), editor de matérias ([[Editor-e-Rich-Text]]), comentários e denúncias com conta ([[Comentarios]], [[Denuncias]]), MFA e idade mínima ([[Autenticacao-e-MFA]]), lockdown ([[Lockdown-e-Auditoria]]), notificações e push ([[Notificacoes-e-Push]]), serviços (tempo, cotações, futebol, hoje na história) ([[Servicos-Tempo-Cotacoes-Futebol]]), PWA ([[PWA-Service-Worker]]), SEO/RSS ([[SEO-e-Previas]]), cookies LGPD ([[Cookies-LGPD]]).

## Estado geral
O README apresenta o projeto como funcional e testado; porém **nenhum teste ou script de verificação está versionado** (ver [[Situacao-dos-Testes]]), então os resultados citados no README não são reproduzíveis a partir do repositório.
