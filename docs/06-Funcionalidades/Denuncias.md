---
tags: [funcionalidade, comunidade, seguranca]
estado: implementado
---

# Denúncias e pautas

**Faz**: conta liberada envia relato (assunto ≤200, texto ≤8000), opção anônima (não grava nome/e-mail) e até **6 anexos** (imagem/PDF). ✅

**Como**: `pages/denuncias.html` + `denuncias.js`: valida arquivos (`fileProblems`), imagens são **redesenhadas no canvas** (`cleanImage`, JPEG 0,85, sem metadados), envio ao bucket privado `report-files` (`Reports.upload`, pasta por `newFolder`), depois insere em `reports` com a lista `attachments` (checada por `report_attachments_ok`). Formulário `method="post"` com listener síncrono.
**Painel**: `admin-denuncias.html` (`initReports`, `attachmentsHTML`, `fillAttachments`): coordenação lê, abre anexos por URL temporária, exclui (auditado).
**Permissões**: ver [[Politicas-RLS-e-Privilegios]], [[Storage-Buckets]]. Limites: 150 denúncias/10 min globais; 20 arquivos/10 min por conta.
**Riscos**: anexo órfão se a denúncia falhar; PDFs não são sanitizados (apenas tipo/tamanho validados; o formulário avisa que podem trazer o nome do autor nas propriedades). Antes da migração 18 o `owner_id` do Storage identificava a conta mesmo na anônima.

**Atualização 04/12/2026**: campo "Relato detalhado" com altura mínima 150 px, máxima 400 px e redimensionamento só vertical (regra só para `#relato`); imagem de fundo nova (`assets/img/institucional/denuncia-*.webp`); CAPTCHA conferido no servidor antes do insert ([[CAPTCHA-Comentarios-e-Denuncias]]) — se recusado, o texto continua no formulário.

## Anonimato garantido pelo banco (migração 18, 🔲 não aplicada; ensaiada em 05/12/2026)
A tabela `reports` nunca teve a conta de quem enviou; os rastros eram outros. Agora, no insert (gatilho `reports_protect`):
- **Toda denúncia**: cada anexo precisa ser um objeto do bucket `report-files` enviado pela **própria conta** (`owner_id`); caminho inventado ou arquivo de outra pessoa = "anexo inválido".
- **Anônima**: `name` e `email` vazios (check `reports_anonymous_blank` impede o contrário), anexos renomeados `anexo-1.pdf`, `anexo-2.jpg`… (o nome original pode ter o nome da pessoa), `attachment` legado vira "anexo", **hora arredondada para a hora cheia** e os arquivos perdem o dono no Storage (`owner`/`owner_id` nulos).
- **CAPTCHA**: o passe de denúncia é **apagado** ao ser usado (não fica conta + hora de uso); o de comentário continua marcado como usado.
- **Painel** (`admin-denuncias.html`): blocos separados **Identificadas** e **Anônimas**; na anônima a data aparece como "Por volta de…"; links dos anexos valem **15 minutos** (antes 1 hora).
- **Modo local**: `Reports.add` espelha (nome/e-mail vazios, `anexo-N.ext`, hora cheia).
- **Limites conhecidos**: os registros de acesso da plataforma (Supabase/Cloudflare) guardam quem fez cada requisição (só quem administra o projeto vê); o cadastro da conta continua existindo (é preciso conta para denunciar); o texto do relato pode identificar a pessoa.
