---
tags: [seguranca, papeis]
---

# Papéis e permissões

Fonte de verdade: SQL ([[Politicas-RLS-e-Privilegios]], [[Funcoes-e-Triggers]]). O JS (`Auth.role/isStaff/isEditor/allowedStatuses/canEditNews/isOwnNews/assignableRoles/canGiveBadges/isCollaborator/canManageEditors/divisions`) só espelha para a interface: gatear páginas com `isStaff()`/`isEditor()`, **nunca** `isAdmin()` (exceto o que é só do admin).

| Cargo | Como se obtém | Pode |
|---|---|---|
| `leitor` | padrão do cadastro | comentar, denunciar, favoritar, seguir, perfil; MFA opcional |
| `professor` | `set_member_role` (admin ou coordenador) | como jornalista, **só divisão `educa`**; até "aprovada" |
| `jornalista` | idem | cria/edita as próprias matérias (e onde é colaborador) até "aprovada"; lê todas; audiência; vê versões só das suas |
| `coordenador` | só o **admin** dá | publica/agenda/arquiva/exclui/corrige qualquer matéria; autores; selos e tags; denúncias; moderação; coloca/tira jornalistas e professores; selos de perfil a leitores/jornalistas; lockdown; lê auditoria; **bane leitores**; vê contas (IP mascarado); cadastra/ativa/sincroniza fontes RSS; vê a aparência |
| `admin` | **somente SQL Editor** (`03_promover_admin.sql`) | tudo; dá selos a qualquer conta (menos admins); recebe alertas de segurança; **bane qualquer conta menos admins**; bloqueia redes (IP); vê IP completo das sessões; **aprova/revoga fontes RSS**; muda a **aparência** do site |

Regras de `set_member_role`: ninguém muda o próprio cargo; admin não é alterado pela API; coordenador só alterna entre `leitor/jornalista/professor`; cada mudança vai para `role_changes`; mexer em coordenação notifica admins. O trigger `profiles_protect_role` reverte mudança direta de `role` vinda da API.

## Estados da conta
`account_ok()` falso (sem idade confirmada, MFA pendente, sessão encerrada, **conta banida** ou **rede bloqueada**, essa última exceto admin) ⇒ nenhuma escrita em nome próprio e nenhum poder de equipe. Ninguém bane a si mesmo; administradores não são banidos nem bloqueados pela API.

## Atenção
- `is_staff()` inclui professor: ele também lê tudo e cria tags (🟡 [[Pendencias-e-Debitos-Tecnicos]]).
- `03_promover_admin.sql` mostra só admin/coordenador/jornalista na conferência (omite professor).
