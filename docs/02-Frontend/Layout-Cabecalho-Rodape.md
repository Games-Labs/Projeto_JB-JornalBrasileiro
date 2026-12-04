---
tags: [frontend, layout]
---

# `layout.js`: cabeçalho, rodapé e extras

Arquivo: `assets/js/layout.js` (465 linhas). Roda em **toda** página; injeta em `#site-top`/`#site-bottom`.

## Montagem ✅
- **Imediata** (sem esperar dados): cabeçalho (navegação, busca, tema, menu lateral/offcanvas), rodapé, controles de acessibilidade, banner/janela de cookies.
- **Depende de dados**: `#userArea` espera `JB.authReady`; ticker espera `JB.ready` (`fillTicker`). **Nunca** colocar header/footer atrás de uma promise de dados (causou página em branco com Supabase lento).
- Blocos: `ticker()`, `header()`, `SECTIONS`/`SERVICES` (menus), `ICONS` (SVG inline), `a11yControls()`/`paintA11y()`, `footer()` com `SOCIAL`, `cookieUI()`/`initCookies()`, `notifMenu()`/`initNotifs()` (sino, atualiza a cada 60 s e só com aba visível), `accountNotice()`, `mfaGate()`, `lockdown(st)`, `setDivision(div)` (expõe `JB.ui.setDivision`).
- Redes sociais: `SOCIAL` em `layout.js` precisa ficar **igual** a `SOCIAL` em `functions/_lib/seo.js`.

## Estados especiais
- **Conta não liberada** (idade/MFA): aviso fixo; `ACCOUNT_FLOW` isenta login, recuperação, segurança, offline.
- **MFA pendente**: redireciona para `seguranca.html`.
- **Lockdown**: equipe vê faixa vermelha; demais veem `section.lockdown-screen` (apenas sobreposição de interface; o bloqueio real é do banco).
- **PWA**: registra `sw.js` só em `https?:` **e** `JB.mode === 'supabase'`; recarrega páginas de leitura (`READING`) quando o app instalado volta após ≥5 min em segundo plano, sem recarregar se houver campo digitado; chama `registration.update()`. Ver [[PWA-Service-Worker]].
- **Visitas**: `Visits.hit()` (não em admin/editor). Ver [[Visitas-e-Audiencia]].
- **Aparência** (04/12/2026): `appearance(st)` roda depois de `site_status`: `html.jb-no-educa` (JB Educa oculto), `html[data-decoration]` + `.deco-strip` no `#site-top`, `#site-banner` com a mensagem escapada. Exposta como `JB.ui.appearance`. Ver [[Aparencia-do-Site]].

## Correção do "Sair" (04/12/2026, item 1.1 do plano)
Causa: `layout.js` usava `Notifications` sem tirá-lo de `JB` → `ReferenceError` dentro do `JB.authReady.then`, que parava antes de ligar o botão "Sair" (o clique não fazia nada; também era o erro "Notifications is not defined" do console). Agora `Notifications` é importado, o "Sair" usa um listener delegado registrado na hora (não depende de dados) e o sino roda isolado em `try`. `perfil.js` usa `location.replace` depois do logout (o "voltar" não reabre a página logada). Testado no modo local: sair, recarregar e conferir que a sessão não volta.

## Largura do cabeçalho (regras de CSS)
Navegação expande em `xxl`. Controles com 36 px. Abaixo de `xxl` o dropdown do usuário é estático dentro do menu (`data-bs-display="static"`); busca com `flex:1 1 0; width:0`; inputs ≥16 px (iOS). Larguras fixas só em `@media (min-width:1400px)`. Verificar sem rolagem horizontal em 320, 390, 1500 e 1920 px. Ver [[CSS-Temas-e-Acessibilidade]].
