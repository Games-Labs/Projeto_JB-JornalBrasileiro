---
tags: [funcionalidade, painel, moderacao, seguranca]
estado: implementado (UI testada no modo local; RPCs ensaiadas no banco)
atualizado: 2026-12-04
---

# Contas e banimentos (painel)

**Onde**: `pages/admin-usuarios.html` → `initUsers()` em `assets/js/admin.js`; dados por `JB.Moderation` (`supabase-backend.js`).
**Lista**: todas as contas, **paginada no servidor** (25 por página, `admin_users(p_query, p_filter, p_limit, p_offset)` devolve também `total`). Busca por nome/e-mail; filtros: equipe, leitores, banidas agora, sem idade confirmada, equipe sem MFA. "Detalhes" abre sessões (IP completo para admin, mascarado para coordenação), banimentos anteriores, pedido de recuperação de MFA (com **Aprovar/Recusar** para administradores quando é da equipe, migração 17 🔲), quantos **códigos de recuperação** valem e histórico (40 eventos da auditoria) — `admin_user_detail(id)`. Ver [[Recuperacao-MFA-por-Email]].

## Banimento ✅
`ban_account(id, motivo, dias | null)`: grava em `account_bans`, define `auth.users.banned_until` (permanente = 100 anos), **apaga as sessões e as inscrições de push** da conta. `unban_account(ban, motivo)` desfaz. Motivo obrigatório (3–500), prazo 1–3650 dias ou permanente.
**Quem pode** (`can_moderate`, no banco): coordenação só bane **leitores**; administração bane qualquer um **menos administradores**; ninguém bane a si mesmo. O painel só espelha essa regra para esconder botões.
Enquanto banida, `my_role()` devolve nada (sem poderes) e o login é recusado pelo Supabase.

## Bloqueio de rede (IP) ✅ — só administrador
Complemento para quem cria contas novas: `block_network(motivo, dias 1–90, user | rede)`. Da conta: IPv4 /32 e IPv6 /64 de cada sessão aberta; manual: rede no máximo /24 (IPv4) ou /48 (IPv6). Tabela `ip_blocks` (leitura só admin). `session_network_blocked()` faz `my_role()` negar poderes e o RLS de escrita recusar comentários/denúncias da rede. **Nunca vale para administradores.** Auditoria guarda o IP mascarado.
**Riscos**: IP compartilhado (escola, operadora com CGNAT) atinge inocentes; IP muda. Por isso prazo curto e uso como complemento. Ver [[Vulnerabilidades-e-Riscos]].
**Auditoria**: `account.ban`, `account.unban`, `site.ip_block`, `site.ip_unblock` ([[Lockdown-e-Auditoria]]).
**Modo local**: lista as contas do navegador; banir/bloquear respondem "Disponível só no site publicado".
