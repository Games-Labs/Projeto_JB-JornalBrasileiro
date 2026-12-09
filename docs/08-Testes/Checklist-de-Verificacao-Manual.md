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
1. **Segredos**: `GET /api/push` e `GET /api/verify` devolvem `configured: true`; aba Segurança com "Notificações push" e "CAPTCHA em comentários e denúncias" verdes. Isso **não** prova que os valores batem com o Vault: comente uma vez (deve aparecer um passe em `captcha_passes`) e veja `net._http_response` depois de uma notificação (200, não 401).
2. **Push**: seguir uma matéria em outro aparelho, atualizar a matéria e receber o aviso com o site fechado; conferir o log `JB push:` sem falhas.
3. **Dispositivos**: entrar em dois navegadores; em um, "Desconectar" o outro; no outro, uma ação da equipe passa a ser recusada.
4. **Recuperação do MFA**: template Magic Link com `{{ .Token }}`; pedir o código, registrar o pedido, ver o aviso no sino; entrar com o app **cancela**; repetir e concluir depois de 24 h (o fator some e as outras sessões caem).
5. **Banimento**: coordenador bane um leitor (sessões caem, login recusado); coordenador **não** consegue banir jornalista; admin bloqueia a rede de um leitor e confere que comentários dessa rede são recusados; desfazer tudo.
6. **CAPTCHA**: com os segredos, comentar e denunciar passam; chamar o insert direto pela API sem passar por `/api/verify` é recusado ("captcha").
7. **Aparência**: decoração com agenda futura não aparece; mensagem com `<` é recusada; JB Educa oculto some do menu para visitante e aparece com aviso para a equipe; "Restaurar o padrão". Desde 05/12/2026: a prévia mostra a capa com o cordão (Computador/Celular, Claro/Escuro) — se aparecer escondida com aviso, a CSP publicada está sem `'self'` em `frame-src`; com Natal no ar, cordão acima do cabeçalho e do rodapé, parado com "Menos animação" e ausente no alto contraste.
8. **RSS**: coordenação cadastra (pendente), admin aprova, ativa, sincroniza (itens na capa com link para a origem); revogar apaga os itens.
9. **Paginação**: 1920 px e 320 px nas listas; `?p=` fora do intervalo vai para a última página.
10. **Capa (05/12/2026)**: manchete com foto e texto sobre ela no computador, empilhada no celular; sem rolagem horizontal em 320/390/1500/1920 px; vídeo de uma matéria tocando (`youtube-nocookie`); Turnstile completando o desafio no login.


## Depois das migrações 16–18 e do PKCE (contas de teste no site publicado)
1. **Professor**: no painel não aparecem rascunhos/agendadas do jornal nem "Audiência e visitas"; ele cria/edita material do Educa normalmente; com o lockdown ligado vê o Educa e o aviso próprio.
2. **Códigos de recuperação**: ativar o app, gerar, guardar; sair, entrar com a senha, "Usar um código de recuperação" → app removido, aviso no sino; o mesmo código não serve de novo; gerar de novo invalida os antigos.
3. **Recuperação por e-mail**: com códigos válidos é recusada; sem códigos pede a senha; jornalista fica "aguardando aprovação"; admin aprova em Contas e banimentos; conclui depois de 24 h.
4. **Denúncia anônima**: enviar com anexo; no painel aparece em "Anônimas", "Por volta de…", `anexo-1.…`; no Storage o arquivo está sem dono.
5. **PKCE**: cadastro novo → link de confirmação no mesmo navegador entra direto; em outro navegador mostra "E-mail confirmado"; recuperação de senha pelo link no mesmo navegador abre o formulário; Google entra; o código numérico da recuperação continua funcionando em outro aparelho.
6. **Troca de senha** com "Secure password change" ligado: continua sem pedir código (a senha atual abre sessão nova).
7. **supabase-js 2.120.0**: o link de e-mail volta com `&sb_flow_id=` e precisa abrir normalmente (Redirect URLs com `/**`); sair e entrar de novo; sessão continua ao recarregar e em outra aba; sair em uma aba tira a outra da área logada; upload de imagem no editor e anexo em denúncia; abrir anexo no painel (link de 15 min). Se o login quebrar, volte à 2.45.4 ([[Supabase-JS-Versao]]).
