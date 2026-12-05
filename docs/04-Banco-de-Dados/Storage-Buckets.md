---
tags: [banco, storage]
---

# Storage (buckets)

| Bucket | Público | Limite | MIME | Escrita | Leitura |
|---|---|---|---|---|---|
| `news-images` | **sim** | 2 MB | jpeg, png, webp, gif | equipe (`is_staff`) envia; editor **ou dono** troca/apaga | pública (URL) |
| `report-files` | **não** | 5 MB | jpeg, png, webp, pdf | conta liberada, site aberto (ou equipe) e ≤20 arquivos/10 min (`report_upload_ok`) | só editor, por URL temporária; editor apaga |

## Uso no código
- `JB.Media.upload` (`supabase-backend.js`): imagens redimensionadas no canvas (WebP 0,82 ou JPEG) em `editor.js`/`admin.js`; `removeImage`/`bucketPath` apagam a imagem antiga ao trocar/excluir a matéria.
- Denúncias: `denuncias.js` redesenha imagens para JPEG 0,85 (remove metadados) e valida arquivos; `Reports.upload/newFolder/fileUrls/removeFiles`. Caminho exigido: `<uuid>/<uuid>.(jpg|webp|png|pdf)` (`report_attachments_ok`).
- Avatares de perfil **não** usam Storage: data URL JPEG 256 px em `profiles.avatar`.

## Limitações conhecidas
- Imagem de meio de texto removida na edição permanece no bucket (versões antigas podem usá-la).
- Anexo enviado de uma denúncia que depois falhou fica órfão em `report-files`. O Storage registra `owner_id`; com a migração 18 (✅ aplicada em 05/12/2026) o gatilho `reports_protect` **apaga o dono** (`owner`/`owner_id` nulos) dos anexos de denúncia anônima no momento do insert e só aceita anexos enviados pela própria conta. Links temporários do painel: **15 minutos** (antes 1 hora).
- Políticas de Storage ficam em `storage.objects`; nomes: `news-images: equipe lista/envia/editor ou dono troca/apaga`, `report-files: conta envia/editor le/editor apaga`.
