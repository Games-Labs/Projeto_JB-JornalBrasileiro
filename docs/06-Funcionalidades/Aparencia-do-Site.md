---
tags: [funcionalidade, painel, layout]
estado: implementado (testado no modo local; leitura pública conferida em produção)
atualizado: 2026-12-04
---

# Aparência do site (JB Educa visível, decorações, mensagem)

**Onde**: `pages/admin-aparencia.html` → `initAppearance()` em `admin.js`. Coordenação **vê**; só **administrador** salva (`set_site_appearance`, no banco).
**Opções**:
- **Mostrar o JB Educa** (`site_settings.educa_visible`): desligado, `layout.js::appearance()` põe `html.jb-no-educa` (o CSS esconde links para `educa.html` no menu, capa e rodapé) e `educa.html` mostra "JB Educa indisponível" ao público; a equipe vê a página com um aviso. Os materiais continuam no banco e legíveis pela API (é só a tela).
- **Decoração temática** (`decoration`: natal, ano-novo, carnaval, páscoa, junina, independência): **cordão decorativo** (`.deco-garland[data-garland]`, 05/12/2026; antes era a faixa `.deco-strip`) entre o ticker e o cabeçalho **e** acima do rodapé, no fluxo da página (nunca cobre botão nem texto; `aria-hidden`; `pointer-events: none`). 64 peças de 50 px num fio em curvas (máscara SVG em `data:`, liberada pela CSP em `img-src`); o formato muda com a data: lâmpadas de vidro com reflexo e brilho no Natal (piscam devagar, fora de sincronia, 2,7 a 4,1 s), estrelas que cintilam no Ano-novo, losangos no Carnaval, ovos na Páscoa, bandeirinhas na festa junina e flâmulas na Independência. Cores pelos tokens `--deco-1..4` com variante escura. Animação **parada** com `prefers-reduced-motion` ou a preferência do site (`data-motion="reduce"`); cordão **some** no alto contraste e na impressão. `layout.js` monta com `garland(deco)` (exposta como `JB.ui.garland`).
- **Mensagem no topo** (`banner_message`, ≤200, sem `<`/`>`, conferido no banco e no JS) — sempre inserida escapada (`util.esc`).
- **Agenda**: `decoration_starts`/`decoration_ends` (opcionais). Fora do período, `site_status()` devolve decoração e mensagem vazias (o Educa não depende da agenda).
- **Tela redesenhada (05/12/2026)**: blocos Tema da temporada, Quando fica no ar, Mensagem no topo e JB Educa. Temas em **cartões** (rádios `name="decoration"`, a opção escolhida ganha `.is-checked`), cada um com o cordão de verdade numa miniatura do topo e o **período sugerido** (Natal 1º/12–6/1, Ano-novo 26/12–2/1, Carnaval sábado a quarta de cinzas, Páscoa domingo de Ramos à segunda, Junina 1–30/6, Independência 1–7/9; Carnaval e Páscoa calculados pela data da Páscoa do ano). Botão **Usar o período sugerido** e **Sem datas**; selo de situação (No ar / Agendado / Período encerrado / Site sem decoração) e aviso de alterações não salvas.
- **Prévia real da capa**: `<iframe data-jb-preview src="../index.html">` reduzido (Computador 1280 px / Celular 390 px, Claro/Escuro), `inert` e sem clique. O painel aplica o formulário com `JB.ui.appearance` dentro do quadro; no quadro, `layout.js` não aplica a aparência salva, não conta visita, não mostra cookies nem liga o sino. Usa `frame-src 'self'` da CSP (05/12/2026) e `sandbox="allow-scripts allow-same-origin"` ([[CSP-e-Cabecalhos]]); se o quadro for bloqueado (CSP antiga ou site aberto como arquivo), ele some e aparece um aviso; os cartões continuam mostrando a decoração.
- **Restaurar o padrão** e **Desfazer alterações não salvas** (marcam o rádio direto: atribuir `''` a um `RadioNodeList` não marca "Nenhum" no Chrome).

**Leitura**: `site_status()` (anon) agora devolve `{lockdown, message, since, educa, decoration, banner}`; `site_appearance()` (coordenação) devolve também a agenda e quem mudou. Auditoria `site.appearance`.
**Limite**: aplicado depois que `site_status` responde (pequeno atraso na primeira pintura); sem HTML arbitrário por desenho.
