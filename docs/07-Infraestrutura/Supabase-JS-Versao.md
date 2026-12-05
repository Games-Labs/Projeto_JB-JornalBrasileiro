---
tags: [infraestrutura, dependencias, seguranca]
estado: atualizado para a 2.120.0 no código (05/12/2026); falta o teste com contas reais no site publicado
atualizado: 2026-12-05
---

# supabase-js: versão, vulnerabilidades e atualização

**Versão em uso**: `@supabase/supabase-js` **2.120.0** (a mais recente em 05/12/2026), build UMD em `assets/vendor/supabase/supabase.js` (sem gerenciador de pacotes; ver [[Mapa-de-Arquivos]]). Antes: 2.45.4.

## Como foi atualizado (05/12/2026)
- Baixado com `npm pack @supabase/supabase-js@2.120.0` numa pasta isolada (sem instalar nem rodar scripts); a integridade do pacote (`sha512-OYTEJXaN…`) confere com o registro do npm. Copiado só `dist/umd/supabase.js` (SHA-256 `41d8bb73…e474`).
- **Cópia de recuperação da 2.45.4**: `Temporario/supabase-js-2.45.4-recuperacao/supabase.js` (pasta ignorada pelo git, não é publicada; SHA-256 `8596965f…01e7`, igual à do último commit). Para voltar: copiar esse arquivo para `assets/vendor/supabase/supabase.js` (ou `git checkout` do arquivo) e desfazer os dois ajustes abaixo, que funcionam com as duas versões.
- O arquivo novo não usa `eval`/`new Function`; o `Worker` por `blob:` só existe na opção `worker` do Realtime, que o site não usa. A CSP (`_headers`) não muda.

## Vulnerabilidades
- Na 2.45.4: 1 aviso, baixa — GHSA-8r88-6cj9-9fh5 (`@supabase/auth-js` ≤ 2.69.1, caminhos da API montados com id do usuário nos métodos `auth.admin.*`, que exigem `service_role`). Não era explorável aqui; some com a 2.120.0.
- Gitleaks/Semgrep marcaram o `supabase.js` como segredo: falso positivo (código minificado), já registrado em [[Vulnerabilidades-e-Riscos]].

## O que mudou e afeta o JB
- **Recuperação de senha (PKCE)**: o retorno do link agora avisa `PASSWORD_RECOVERY` (na 2.45.4 era `SIGNED_IN`), e a marca no *code verifier* passou de `/PASSWORD_RECOVERY` para `/recovery`. `supabase-backend.js` aceita as duas marcas.
- **Um verifier por pedido**: cada pedido PKCE (cadastro, recuperação, Google) guarda `sb-<ref>-auth-token-flow-<id>-code-verifier` (até 5) e a lista `…-flows-code-verifier`; o último continua também na chave antiga `…-code-verifier`. Os links de e-mail voltam com `?code=…&sb_flow_id=<id>` (o Google, só com `?code=`). O site lê o verifier do pedido (pelo `sb_flow_id`) ou o da chave antiga, e `clearPkce()` apaga todos (código numérico da recuperação aceito; saída sem resposta do servidor).
- As Redirect URLs `https://SEU-SITE.pages.dev/**` já aceitam o parâmetro novo (como o `?next=` e o `?recuperar=1` que o site já usa).
- O resto da API usada pelo site (`signInWithPassword`, `signUp`, `signInWithOAuth`, `signInWithOtp`, `verifyOtp`, `resetPasswordForEmail`, `updateUser` com `nonce`, `reauthenticate`, `mfa.*`, `refreshSession`, `getSession`, `storage.*` com `createSignedUrls`, `from`/`rpc`) continua igual; `AuthRetryableFetchError` e `auth.storageKey` também. O site não passa a opção `lock` (agora obsoleta), então não há aviso no console.

## Testes
- Feitos (05/12/2026, Chrome headless): varredura de console/CSP/rolagem nas 22 páginas públicas com o banco real (44/44) e nas 14 de conta/painel no modo local (28/28); retorno PKCE com o formato novo (`sb_flow_id` + `/recovery`) e o antigo; início do login com o Google (PKCE S256, botão aparece); tela de Segurança com conta simulada; login/cadastro/`next`; editor. Ver [[Situacao-dos-Testes]].
- **Falta**: o roteiro com **contas reais** no site publicado ([[Checklist-de-Verificacao-Manual]]): cadastro com confirmação, login com senha e Google, MFA (código, códigos de recuperação, recuperação por e-mail com aprovação), troca e recuperação de senha, upload de imagem e anexo, painel. Se algo do login falhar e não houver correção rápida, volte à 2.45.4 pela cópia acima.
