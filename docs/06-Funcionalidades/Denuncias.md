---
tags: [funcionalidade, comunidade, seguranca]
estado: implementado
---

# Denúncias e pautas

**Faz**: conta liberada envia relato (assunto ≤200, texto ≤8000), opção anônima (não grava nome/e-mail) e até **6 anexos** (imagem/PDF). ✅

**Como**: `pages/denuncias.html` + `denuncias.js`: valida arquivos (`fileProblems`), imagens são **redesenhadas no canvas** (`cleanImage`, JPEG 0,85, sem metadados), envio ao bucket privado `report-files` (`Reports.upload`, pasta por `newFolder`), depois insere em `reports` com a lista `attachments` (checada por `report_attachments_ok`). Formulário `method="post"` com listener síncrono.
**Painel**: `admin-denuncias.html` (`initReports`, `attachmentsHTML`, `fillAttachments`): coordenação lê, abre anexos por URL temporária, exclui (auditado).
**Permissões**: ver [[Politicas-RLS-e-Privilegios]], [[Storage-Buckets]]. Limites: 150 denúncias/10 min globais; 20 arquivos/10 min por conta.
**Riscos**: anexo órfão se a denúncia falhar; `owner_id` do Storage identifica a conta; PDFs não são sanitizados (apenas tipo/tamanho validados).

**Atualização 04/12/2026**: campo "Relato detalhado" com altura mínima 150 px, máxima 400 px e redimensionamento só vertical (regra só para `#relato`); imagem de fundo nova (`assets/img/institucional/denuncia-*.webp`); CAPTCHA conferido no servidor antes do insert ([[CAPTCHA-Comentarios-e-Denuncias]]) — se recusado, o texto continua no formulário.
