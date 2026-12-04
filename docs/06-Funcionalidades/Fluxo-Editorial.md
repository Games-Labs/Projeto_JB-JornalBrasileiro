---
tags: [funcionalidade, editorial]
estado: implementado
---

# Fluxo editorial

**O que faz**: leva uma matéria de `rascunho → revisao → aprovada → publicada → arquivada`; permite agendar, corrigir, versionar e restaurar. ✅

**Como funciona**
- `JB.STATUS`/`STATUS_FLOW`; `JB.JOURNALIST_STATUSES` = rascunho, revisão, aprovada. `News.all()` devolve só publicadas da divisão `jb`; `News.everything()` tudo (painel). Notícia sem `status` conta como publicada.
- **Agendamento** = `publicada` com `date` futura (`util.isScheduled`); no servidor: RLS (`date <= now()`), `hit_news`, políticas de comentário.
- **Versões**: trigger `news_track_changes` guarda a versão anterior (20 últimas) quando muda um campo de `JB.VERSIONED`; `updated_at` só pelo trigger. Modo local imita em `News.save` (`util.changeKind`). `Versions.load(newsId)`; restauração no painel.
- **Correções** (`corrections`) e **atualizações ao vivo** (`updates`) também atualizam `updated_at` e disparam [[Notificacoes-e-Push]].
- Visualização prévia de não publicadas/agendadas em `article.js` (`previewNote`).

**Arquivos**: `assets/js/editor.js`, `admin.js` (`initNews`), `article.js`, `storage.js` (News), `supabase-backend.js` (News/Versions), SQL `news*`, `news_versions`, `news_track_changes`.
**Tabelas**: `news`, `news_versions`, `audit_log`.
**Permissões**: jornalista/professor até "aprovada" nas próprias/colaboradas; publicar/agendar/arquivar/excluir/manchete = coordenador/admin ([[Papeis-e-Permissoes]]).
**Riscos**: sem paginação (todas as publicadas são baixadas) — ver [[Pendencias-e-Debitos-Tecnicos]]; versões só guardam campos listados (mudar de status não gera versão).
