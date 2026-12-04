---
tags: [funcionalidade, comunidade]
estado: implementado
---

# Comentários

**Faz**: leitores **com conta liberada** comentam em matérias publicadas, editam o próprio texto (marca "editado") e excluem o próprio; coordenação modera. ✅ (visitantes anônimos **não** comentam desde a migração 10).

**Como**: `article.js` (`Comments.add/update/remove`, `canEdit`, `data-cedit/cdel`); `Comments.load(newsId?)` sob demanda; backend em `supabase-backend.js`. Trigger `comments_set_author` força `user_id`/nome; `comments_protect_update` limita update a `text` e define `edited_at`.
**Tabela**: `comments`. **Políticas**: [[Politicas-RLS-e-Privilegios]] (criar/editar/excluir + `account_ok` + lockdown). **Limites**: 5/min por conta (`throttle_inserts`), 2000 caracteres.
**Painel**: `admin-comentarios.html` (`initComments`); exclusões geram auditoria.
**CAPTCHA** (04/12/2026): widget no formulário e liberação conferida no servidor antes do insert ([[CAPTCHA-Comentarios-e-Denuncias]]); exigido depois dos segredos.
**Riscos**: sem moderação prévia; comentários de contas excluídas ficam com `user_id` nulo; texto exibido sempre escapado (`esc`).
