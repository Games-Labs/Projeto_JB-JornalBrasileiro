---
tags: [funcionalidade, painel, layout]
estado: implementado (testado no modo local; leitura pública conferida em produção)
atualizado: 2026-12-04
---

# Aparência do site (JB Educa visível, decorações, mensagem)

**Onde**: `pages/admin-aparencia.html` → `initAppearance()` em `admin.js`. Coordenação **vê**; só **administrador** salva (`set_site_appearance`, no banco).
**Opções**:
- **Mostrar o JB Educa** (`site_settings.educa_visible`): desligado, `layout.js::appearance()` põe `html.jb-no-educa` (o CSS esconde links para `educa.html` no menu, capa e rodapé) e `educa.html` mostra "JB Educa indisponível" ao público; a equipe vê a página com um aviso. Os materiais continuam no banco e legíveis pela API (é só a tela).
- **Decoração temática** (`decoration`: natal, ano-novo, carnaval, páscoa, junina, independência): faixa colorida sob o cabeçalho (`.deco-strip`, tokens `--deco-*` com variante escura). Natal pisca devagar; **parada** com `prefers-reduced-motion` ou a preferência do site (`data-motion="reduce"`); **some** no alto contraste.
- **Mensagem no topo** (`banner_message`, ≤200, sem `<`/`>`, conferido no banco e no JS) — sempre inserida escapada (`util.esc`).
- **Agenda**: `decoration_starts`/`decoration_ends` (opcionais). Fora do período, `site_status()` devolve decoração e mensagem vazias (o Educa não depende da agenda).
- **Prévia** ao vivo (contêiner `[data-deco]`, sem afetar a página do painel), **Restaurar o padrão** e **Desfazer alterações não salvas**.

**Leitura**: `site_status()` (anon) agora devolve `{lockdown, message, since, educa, decoration, banner}`; `site_appearance()` (coordenação) devolve também a agenda e quem mudou. Auditoria `site.appearance`.
**Limite**: aplicado depois que `site_status` responde (pequeno atraso na primeira pintura); sem HTML arbitrário por desenho.
