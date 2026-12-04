---
tags: [funcionalidade, seguranca, contas]
estado: implementado (UI testada só no modo local e sem login; banco ensaiado)
atualizado: 2026-12-04
---

# Dispositivos conectados (sessões)

**Faz**: em `pages/seguranca.html` ("Dispositivos conectados") a pessoa vê os navegadores/aparelhos com a conta aberta (navegador e sistema a partir do User-Agent, data de entrada, último uso, rede **mascarada** e se entrou com o código do app) e pode **desconectar um** ou **todos os outros**. ✅

**Arquivos**: `assets/js/seguranca.js` (seção "Dispositivos conectados"), `JB.Sessions` em `assets/js/supabase-backend.js`, `util.deviceLabel` em `assets/js/storage.js`. Estilos `.session-list` em `style.css`.
**Banco** (migração 12, [[Migrations]]): `my_sessions()`, `end_session(id)`, `end_other_sessions()` sobre `auth.sessions` (security definer, só as sessões de `auth.uid()`); rede por `mask_ip()` (IPv4 /24, IPv6 /48). Auditoria: `account.session_ended`, `account.sessions_ended`.
**Efeito imediato**: `my_role()` agora exige `session_alive()` (o `session_id` do JWT ainda existe em `auth.sessions`). Uma sessão encerrada perde os poderes de equipe **na hora**, mesmo com o JWT ainda válido até expirar; as leituras públicas continuam até o token vencer (limite do Supabase).
**Modo local**: responde "Disponível só no site publicado".
**Riscos**: o User-Agent é informado pelo navegador (pode mentir); a lista serve para reconhecer, não para provar. Ver [[Vulnerabilidades-e-Riscos]].
