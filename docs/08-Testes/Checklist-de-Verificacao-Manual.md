---
tags: [testes, checklist]
---

# Checklist de verificação manual

Derivado das práticas descritas em `CLAUDE.md`/README (Chrome headless + servidor local que aplica `_headers`).

## Antes de publicar uma mudança de front-end
1. Abrir em modo Supabase (rede normal), com rede bloqueada e com rede pendurada: cabeçalho aparece na hora; erro de carga mostra `util.errorHTML`, nunca "sem notícias".
2. Modo local (`file://` com `COLE_AQUI`).
3. Larguras 320, 390, 1500, 1920 px: sem rolagem horizontal, com menu colapsado e dropdown do usuário abertos.
4. Modo escuro, alto contraste, fonte grande, movimento reduzido (e `--force-prefers-no-reduced-motion` em headless).
5. Console sem erros de CSP (scripts/handlers inline, hash do tema).
6. Forms sensíveis: enviar antes do JS carregar não coloca dados na URL.

## Banco (transação revertida)
Para visitante, leitor, jornalista, professor, coordenador, admin: ler publicadas/rascunhos/agendadas, inserir/atualizar `news` em cada status, `comments`, `reports`, funções de cargo/selos, lockdown ligado, conta sem idade/MFA. Limpar `request.jwt.claims` antes de promover (o trigger reverte).

## Functions
`wrangler pages dev .`: prévia de matéria, `sitemap`, `robots`, `rss`, `/api/ext` (fonte inválida → 400), `/api/push` sem segredo → 401/503.

## Auth
Cadastro <16 recusado; Google sem data → confirmação de idade; MFA obrigatório para equipe; recuperação por código e por link; troca de senha encerra outras sessões.

## Depois da migração 12 (site publicado, contas reais)
1. **Segredos**: `GET /api/push` e `GET /api/verify` devolvem `configured: true`; aba Segurança com "Notificações push" e "CAPTCHA em comentários e denúncias" verdes.
2. **Push**: seguir uma matéria em outro aparelho, atualizar a matéria e receber o aviso com o site fechado; conferir o log `JB push:` sem falhas.
3. **Dispositivos**: entrar em dois navegadores; em um, "Desconectar" o outro; no outro, uma ação da equipe passa a ser recusada.
4. **Recuperação do MFA**: template Magic Link com `{{ .Token }}`; pedir o código, registrar o pedido, ver o aviso no sino; entrar com o app **cancela**; repetir e concluir depois de 24 h (o fator some e as outras sessões caem).
5. **Banimento**: coordenador bane um leitor (sessões caem, login recusado); coordenador **não** consegue banir jornalista; admin bloqueia a rede de um leitor e confere que comentários dessa rede são recusados; desfazer tudo.
6. **CAPTCHA**: com os segredos, comentar e denunciar passam; chamar o insert direto pela API sem passar por `/api/verify` é recusado ("captcha").
7. **Aparência**: decoração com agenda futura não aparece; mensagem com `<` é recusada; JB Educa oculto some do menu para visitante e aparece com aviso para a equipe; "Restaurar o padrão".
8. **RSS**: coordenação cadastra (pendente), admin aprova, ativa, sincroniza (itens na capa com link para a origem); revogar apaga os itens.
9. **Paginação**: 1920 px e 320 px nas listas; `?p=` fora do intervalo vai para a última página.

