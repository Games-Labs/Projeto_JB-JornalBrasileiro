---
tags: [indice, jb]
atualizado: 2026-12-05
---

# Jornal Brasileiro (JB): índice da documentação

Cofre do Obsidian em `docs/`. Cada nota descreve o que **existe no código** (auditoria de 04/12/2026, atualizada no mesmo dia com o plano de correções e a migração 12, e em 05/12/2026 com o redesign da capa, os temas sazonais, a aba Aparência e `frame-src 'self'` na CSP — commit `5fdc1a8`), apontando os arquivos reais. Onde o README ou o `CLAUDE.md` dizem algo que o código não confirma, a divergência está em [[Divergencias-Docs-vs-Codigo]].

## Legenda de estado
- ✅ **Implementado** e confirmado lendo o código/SQL.
- 🟡 **Parcial** ou depende de configuração externa que não dá para ver no repositório.
- 🔲 **Planejado** ou ausente (só mencionado em texto).
- ❓ **Não verificado** (afirmação do README, sem leitura do código ou do ambiente real).

## Mapa
| Pasta | Notas |
|---|---|
| **00-Visao-Geral** | [[Visao-Geral]] · [[Modos-de-Execucao]] |
| **01-Arquitetura** | [[Arquitetura-Geral]] · [[Camada-de-Dados-JB]] · [[Contrato-de-Pagina-e-Scripts]] · [[Mapa-de-Arquivos]] |
| **02-Frontend** | [[Paginas-e-Navegacao]] · [[Layout-Cabecalho-Rodape]] · [[CSS-Temas-e-Acessibilidade]] · [[Editor-e-Rich-Text]] · [[Painel-Administrativo]] · [[Animacoes]] |
| **03-Backend** | [[Supabase-Backend-JS]] · [[Cloudflare-Functions]] · [[Servicos-Externos]] |
| **04-Banco-de-Dados** | [[Tabelas]] · [[Funcoes-e-Triggers]] · [[Politicas-RLS-e-Privilegios]] · [[Migrations]] · [[Storage-Buckets]] |
| **05-Seguranca** | [[Autenticacao-e-MFA]] · [[Papeis-e-Permissoes]] · [[CSP-e-Cabecalhos]] · [[Lockdown-e-Auditoria]] · [[Vulnerabilidades-e-Riscos]] |
| **06-Funcionalidades** | [[Fluxo-Editorial]] · [[Tipos-de-Conteudo]] · [[Texto-Rico-Midia-e-Graficos]] · [[Comentarios]] · [[Denuncias]] · [[Favoritos-Historico-Central]] · [[Notificacoes-e-Push]] · [[JB-Educa]] · [[Tags-e-Selos]] · [[Equipe-e-Cargos]] · [[Perfis-Publicos]] · [[Cadastro-e-Login]] · [[Recuperacao-de-Senha]] · [[Cookies-LGPD]] · [[Servicos-Tempo-Cotacoes-Futebol]] · [[Visitas-e-Audiencia]] · [[Newsletter]] · [[Busca-e-Listagens]] · [[Sessoes-e-Dispositivos]] · [[Recuperacao-MFA-por-Email]] · [[Moderacao-de-Contas]] · [[CAPTCHA-Comentarios-e-Denuncias]] · [[Aparencia-do-Site]] · [[Integracoes-RSS]] · [[Paginacao]] |
| **07-Infraestrutura** | [[Cloudflare-Pages-e-Deploy]] · [[Supabase-Projeto-e-Configuracao]] · [[Estado-Real-Supabase]] · [[PWA-Service-Worker]] · [[SEO-e-Previas]] · [[Segredos-e-Variaveis]] · [[Supabase-JS-Versao]] |
| **08-Testes** | [[Situacao-dos-Testes]] · [[Checklist-de-Verificacao-Manual]] |
| **09-Decisoes-Tecnicas** | [[Decisoes-Tecnicas]] |
| **10-Tarefas-Pendentes** | [[Pendencias-e-Debitos-Tecnicos]] · [[Duvidas-Nao-Verificadas]] · [[Divergencias-Docs-vs-Codigo]] |

## Como usar (inclusive para o Claude Code)
1. Antes de mexer num módulo, abra a nota da área e a da funcionalidade.
2. Depois de mudar código, atualize a nota correspondente (ver `CLAUDE.md`, seção "Documentação").
3. Nunca coloque senhas, tokens ou chaves privadas nestas notas.

> Atenção: tudo em `docs/` que **não** está no `.gitignore` é versionado **e publicado** pelo Cloudflare Pages (o diretório de saída é `/`). Ver [[Vulnerabilidades-e-Riscos]].
