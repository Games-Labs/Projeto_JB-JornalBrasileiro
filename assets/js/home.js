/* Homepage, em ordem de hierarquia:
   manchete + últimas + mais lidas → em andamento (ao vivo) → resumo do dia + especial da semana →
   política e economia → investigação → esportes e tecnologia → editorial e opinião →
   verificação de fatos → mais notícias. Seções sem conteúdo ficam escondidas. */

// Saudação do Hero e serviços: não dependem das notícias, aparecem na hora
(function () {
    'use strict';
    const { util } = JB;
    const $ = id => document.getElementById(id);
    function greet() {
        const d = new Date().toLocaleDateString('pt-BR', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'America/Sao_Paulo' });
        $('greet-hello').textContent = util.greeting() + '!';
        $('greet-date').textContent = d.charAt(0).toUpperCase() + d.slice(1);
    }
    greet();
    setInterval(greet, 60000);   // aba aberta na virada de "Bom dia" para "Boa tarde"
    // Previsão curta ao lado da saudação (mesmo cache do widget de tempo)
    if (JB.Services) JB.Services.greetWeather($('greet-weather'));
    // Widgets de serviço só carregam quando chegam perto da tela
    const boxes = document.querySelectorAll('[data-service]');
    const run = el => { const fn = JB.Services && JB.Services[el.dataset.service + 'Widget']; if (fn && !el.dataset.done) { el.dataset.done = '1'; fn(el); } };
    if (!JB.Services) { boxes.forEach(el => el.closest('.home-services').remove()); return; }
    if ('IntersectionObserver' in window) {
        const io = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { io.unobserve(e.target); run(e.target); } }), { rootMargin: '300px' });
        boxes.forEach(el => io.observe(el));
    } else boxes.forEach(run);
    document.addEventListener('jb:consent', () => boxes.forEach(el => { if (el.dataset.done) { delete el.dataset.done; run(el); } }));
})();

JB.ready.then(function () {
    'use strict';
    const { News, Authors, CATEGORIES, util } = JB;
    const { esc } = util;
    const $ = id => document.getElementById(id);
    const leadEl = $('lead-story');
    const d = new Date().toLocaleDateString('pt-BR', { weekday: 'long', day: 'numeric', month: 'long' });
    $('edition-date').textContent = 'Edição Nacional • ' + d.charAt(0).toUpperCase() + d.slice(1);
    if (JB.loadError) {
        leadEl.innerHTML = util.errorHTML();
        $('front-tops').hidden = true;
        $('latest-news').innerHTML = $('feed-grid').innerHTML = $('daily-brief').innerHTML = '';
        return;
    }
    const all = News.all();
    const OPINION = JB.OPINION_KINDS;
    const isNews = n => !OPINION.includes(n.kind);           // notícias/reportagens (não opinião)
    const isReport = n => isNews(n) && n.kind !== 'checagem';   // blocos por editoria (checagens têm seção própria)
    const used = new Set();
    const take = list => { list.forEach(n => used.add(n.id)); return list; };
    const fresh = list => list.filter(n => !used.has(n.id));
    const cards = (list, col) => list.map(n => '<div class="' + (col || 'col-md-6 col-lg-4') + '">' + util.newsCard(n) + '</div>').join('');
    const catHead = c => '<div class="section-head cat-' + esc(c) + '"><h2 class="section-title">' + esc(CATEGORIES[c].label) + '</h2>' +
        '<a class="small fw-semibold" href="' + esc(util.catUrl(c)) + '">Ver mais →</a></div>';
    // Primeira matéria de cada editoria: com imagem e resumo
    const feature = n => '<article class="mini-card mini-feature' + (util.hasPhoto(n) ? ' has-photo' : '') + '"><a class="mini-feature-media" href="' + esc(util.articleUrl(n)) + '" tabindex="-1" aria-hidden="true">' +
        '<img src="' + esc(util.imgSrc(n)) + '" alt="" loading="lazy"></a><div>' + util.badgesHTML(n) + util.catTag(n.category) +
        '<h3><a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a></h3>' + (n.subtitle ? '<p>' + esc(n.subtitle) + '</p>' : '') +
        '<span class="time">' + util.timeAgo(n.date) + '</span></div></article>';
    // O resumo (linha fina) das chamadas menores nasce escondido: balancePair() mostra só onde há espaço
    const mini = n => '<article class="mini-card">' + util.badgesHTML(n) + util.catTag(n.category) +
        '<h3><a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a></h3>' + (n.subtitle ? '<p class="mini-sub" hidden>' + esc(n.subtitle) + '</p>' : '') +
        '<span class="time">' + util.timeAgo(n.date) + '</span></article>';

    /* 1. Manchete: a marcada pelo editor ou a notícia mais recente */
    const lead = all.find(n => n.featured) || all.find(n => isNews(n) && n.kind !== 'aovivo') || all[0];
    if (lead) {
        take([lead]);
        // Com foto: a foto ocupa a largura toda e o título fica sobre ela. Sem foto: manchete só tipográfica
        // (a ilustração de editoria é genérica demais para abrir a capa).
        const photo = util.hasPhoto(lead);
        leadEl.className = 'lead-story cat-' + lead.category + (photo ? ' has-photo' : ' no-photo');
        leadEl.innerHTML = (photo ? '<a class="lead-media" href="' + esc(util.articleUrl(lead)) + '" tabindex="-1" aria-hidden="true"><img class="lead-img" fetchpriority="high" src="' + esc(util.imgSrc(lead)) + '" alt=""></a>' : '') +
            '<div class="lead-copy">' + util.badgesHTML(lead) + util.catTag(lead.category) +
            '<h1><a href="' + esc(util.articleUrl(lead)) + '">' + esc(lead.title) + '</a></h1>' + (lead.subtitle ? '<p class="subtitle">' + esc(lead.subtitle) + '</p>' : '') +
            '<div class="meta-info">Por <a href="' + esc(util.authorUrl(lead.author)) + '"><strong>' + esc(lead.author) + '</strong></a> • ' + util.timeAgo(lead.date) + (lead.body && lead.body.length ? ' • ' + util.readingTime(lead) + ' min de leitura' : '') + '</div></div>';
    } else {
        leadEl.innerHTML = '<p>Nenhuma notícia publicada no momento.</p>' + (JB.Auth.isStaff() ? '<p><a href="pages/admin.html">Cadastrar notícia no Painel Administrativo</a></p>' : '');
    }

    /* Prévia do texto (manchete e editorial): ocupa a altura que sobra no bloco, ao lado de uma coluna
       mais alta (no mínimo 2 linhas), e termina em "…" quando o texto não cabe.
       fill = só preenche sobra: sem espaço para 2 linhas, o texto some (a caixa não força altura). */
    function excerptHTML(n, more, fill) {
        const sub = (n.subtitle || '').trim();
        const text = (n.body || []).map(util.plainText).map(t => t.replace(/^[PR]:\s*/, '').trim())
            .filter(t => t && t !== sub).join(' ').slice(0, 2000);
        return text ? '<div class="fit-excerpt' + (fill ? ' is-fill' : '') + '"><p>' + esc(text) + '</p></div>' + (more ? '<a class="excerpt-more" href="' + esc(util.articleUrl(n)) + '">' + more + '</a>' : '') : '';
    }
    function fitExcerpt(root) {
        const box = root.querySelector('.fit-excerpt');
        if (!box) return;
        const p = box.firstElementChild, fill = box.classList.contains('is-fill');
        const fit = () => {
            const cs = getComputedStyle(p), lh = parseFloat(cs.lineHeight) || 24;
            const lines = Math.floor((box.clientHeight - (parseFloat(cs.marginBottom) || 0) + 1) / lh);
            if (fill) p.hidden = lines < 2;
            p.style.webkitLineClamp = p.style.lineClamp = String(Math.max(2, lines));
        };
        fit();
        if (window.ResizeObserver) new ResizeObserver(fit).observe(box);
    }

    /* 2. Chamadas: uma grande (de preferência com foto) e duas menores, logo abaixo da manchete */
    const cand = fresh(all).filter(n => isReport(n) && n.kind !== 'aovivo').slice(0, 8);
    const topMain = cand.find(util.hasPhoto) || cand[0];
    const tops = topMain ? [topMain].concat(cand.filter(n => n !== topMain).slice(0, 2)) : [];
    take(tops);
    // A grande estica até a altura das duas menores; o começo do texto ocupa o espaço que sobrar embaixo
    const topCard = (n, big) => '<article class="top-story' + (big ? ' top-main' : '') + ' cat-' + esc(n.category) + '">' +
        '<a class="top-media" href="' + esc(util.articleUrl(n)) + '" tabindex="-1" aria-hidden="true"><img src="' + esc(util.imgSrc(n)) + '" alt="" loading="lazy" decoding="async"></a>' +
        '<div class="top-copy">' + (big ? '<div class="top-kicker">' : '') + util.badgesHTML(n) + util.catTag(n.category) + (big ? '</div><h2>' : '<h3>') + '<a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a>' + (big ? '</h2>' : '</h3>') +
        (big && n.subtitle ? '<p>' + esc(n.subtitle) + '</p>' : '') + (big && tops.length > 1 ? excerptHTML(n, '', true) : '') + '<span class="time">' + util.timeAgo(n.date) + '</span></div></article>';
    $('front-tops').innerHTML = tops.length ? topCard(tops[0], true) + (tops.length > 1 ? '<div class="top-side">' + tops.slice(1).map(n => topCard(n)).join('') + '</div>' : '') : '';
    $('front-tops').hidden = !tops.length;
    if (tops.length > 1) fitExcerpt($('front-tops').querySelector('.top-main'));

    /* 3. Últimas publicações: linha do tempo com o horário (o que já está na manchete e nas chamadas fica de fora) */
    const hhmmBR = d => esc(new Date(d).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit', timeZone: 'America/Sao_Paulo' }));
    const isToday = d => new Date(d).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' }) === new Date().toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' });
    $('latest-news').innerHTML = all.filter(n => n !== lead && !tops.includes(n)).slice(0, 6).map(n =>
        '<li class="cat-' + esc(n.category) + '"><time datetime="' + esc(n.date) + '">' + (isToday(n.date) ? hhmmBR(n.date) : esc(new Date(n.date).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' }))) + '</time>' +
        '<div>' + util.catTag(n.category) + '<a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a></div></li>').join('') || '<li class="latest-empty text-muted small">Sem outras publicações.</li>';

    /* 3. Em andamento: coberturas ao vivo abertas */
    const live = all.filter(n => n.kind === 'aovivo' && n.live).slice(0, 3);
    if (live.length) {
        const hhmm = d => esc(new Date(d).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }));
        const recent = n => (n.updates || []).slice().sort((a, b) => new Date(b.date) - new Date(a.date));
        $('home-live').hidden = false;
        if (live.length === 1) {   // uma só: cartão largo com as últimas atualizações (antes sobravam 2/3 da linha vazios)
            const n = live[0], ups = recent(n).slice(0, 3);
            $('home-live-list').innerHTML = '<div class="col-12"><a class="live-card live-card-wide" href="' + esc(util.articleUrl(n)) + '">' +
                '<div class="live-card-main">' + util.liveBadge() + '<strong class="live-title">' + esc(n.title) + '</strong>' +
                (n.subtitle ? '<span class="small">' + esc(n.subtitle) + '</span>' : '') + '<span class="live-cta">Acompanhar a cobertura →</span></div>' +
                (ups.length ? '<ol class="live-updates" aria-label="Últimas atualizações">' + ups.map(u => '<li><span class="live-time">' + hhmm(u.date) + '</span><span>' + esc(u.text) + '</span></li>').join('') + '</ol>' : '') +
                '</a></div>';
        } else {
            const col = live.length === 2 ? 'col-md-6' : 'col-md-6 col-lg-4';
            $('home-live-list').innerHTML = live.map(n => {
                const last = recent(n)[0];
                return '<div class="' + col + '"><a class="live-card" href="' + esc(util.articleUrl(n)) + '">' + util.liveBadge() +
                    '<strong>' + esc(n.title) + '</strong>' + (last ? '<span class="small">' + hhmm(last.date) + ' — ' + esc(last.text) + '</span>' : '') + '</a></div>';
            }).join('');
        }
        take(live);
    }

    /* 4. Resumo do dia: principais acontecimentos das últimas 24 h, em poucas linhas */
    const dayAgo = Date.now() - 864e5;
    let brief = all.filter(n => isNews(n) && new Date(n.date) >= dayAgo);
    if (brief.length < 3) brief = all.filter(isNews);
    $('daily-brief').innerHTML = brief.slice(0, 6).map(n => '<li><span class="brief-time">' + esc(new Date(n.date).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })) + '</span>' +
        '<div><a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a><span class="brief-cat"> · ' + esc(util.catLabel(n.category)) + '</span></div></li>').join('') || '<li class="text-muted">Sem publicações hoje.</li>';

    /* 5. Especial da semana: reportagem mais recente (ou a investigação mais recente) */
    const weekAgo = Date.now() - 7 * 864e5;
    const special = fresh(all).find(n => n.kind === 'reportagem' && new Date(n.date) >= weekAgo) || fresh(all).find(n => n.kind === 'reportagem') || fresh(all).find(n => n.category === 'investigacao');
    if (special) {
        take([special]);
        $('home-special').hidden = false;
        $('home-special-body').innerHTML = '<article class="special-card"><img src="' + esc(util.imgSrc(special)) + '" alt="' + esc(special.title) + '" loading="lazy">' +
            '<div>' + util.badgesHTML(special) + util.catTag(special.category) +
            '<h3><a href="' + esc(util.articleUrl(special)) + '">' + esc(special.title) + '</a></h3><p>' + esc(special.subtitle) + '</p>' +
            '<span class="meta-info">' + util.readingTime(special) + ' min de leitura • Por ' + esc(special.author) + '</span></div></article>' +
            excerptHTML(special, '', true);   // começo do texto embaixo do cartão, na altura que o Resumo do dia deixa livre
        fitExcerpt($('home-special-body'));
    }

    /* 6. Blocos por editoria */
    // Duplas lado a lado (a partir de 992 px, col-lg-6): mede onde termina o conteúdo de cada coluna
    const pairs = [];
    const sideBySide = () => window.matchMedia('(min-width: 992px)').matches;
    // offsetTop ignora o deslocamento da animação de entrada (motion.js), que getBoundingClientRect contaria
    const colBottom = col => { const l = col.lastElementChild || col; return l.offsetTop + l.offsetHeight; };
    function balancePair(box) {
        const cols = [...box.children];
        cols.forEach(c => c.querySelectorAll('.mini-sub').forEach(p => { p.hidden = true; p.classList.remove('is-1'); }));
        if (cols.length !== 2 || !sideBySide()) return;
        const h = cols.map(colBottom), s = h[0] <= h[1] ? 0 : 1, fits = () => colBottom(cols[s]) <= h[1 - s] + 1;
        for (const p of cols[s].querySelectorAll('.mini-sub')) {
            p.hidden = false;
            if (fits()) continue;
            p.classList.add('is-1');   // não cabem 2 linhas: tenta 1 (termina em "…")
            if (!fits()) { p.hidden = true; p.classList.remove('is-1'); }
            break;
        }
    }
    document.querySelectorAll('.home-section').forEach(sec => {
        const cats = sec.dataset.home.split(',');
        if (sec.querySelector('[data-grid]')) {   // uma editoria, em grade
            const list = take(fresh(News.byCategory(cats[0]).filter(isReport)).slice(0, 3));
            if (list.length) { sec.hidden = false; sec.querySelector('[data-grid]').innerHTML = cards(list); }
            return;
        }
        // Em dupla, as duas colunas mostram a mesma quantidade (o que sobra vai para "Mais notícias"),
        // para não deixar espaço vazio embaixo da mais curta
        const lists = cats.map(c => ({ c, list: fresh(News.byCategory(c).filter(isReport)) })).filter(x => x.list.length);
        const box = sec.querySelector('[data-cols]');
        sec.hidden = !lists.length;
        if (!lists.length) return;
        if (lists.length === 1) {   // só uma editoria com matérias: largura toda, em grade
            const { c, list } = lists[0];
            box.innerHTML = '<div class="col-12">' + catHead(c) + '<div class="row g-4">' + cards(take(list.slice(0, 3))) + '</div></div>';
            return;
        }
        const k = Math.min(3, ...lists.map(x => x.list.length));
        box.innerHTML = lists.map(({ c, list }) => {
            const shown = take(list.slice(0, k));
            return '<div class="col-lg-6">' + catHead(c) + feature(shown[0]) + shown.slice(1).map(mini).join('') + '</div>';
        }).join('');
        // Lado a lado, a coluna mais curta (ex.: a outra abre com foto) ganha mais chamadas reais da
        // própria editoria enquanto couberem; o que sobrar é preenchido com o resumo das chamadas.
        if (sideBySide()) {
            const pools = lists.map(x => x.list.slice(k));
            for (let i = 0; i < 4; i++) {
                const cols = [...box.children], h = cols.map(colBottom), s = h[0] <= h[1] ? 0 : 1;
                const next = pools[s].find(n => !used.has(n.id));
                if (!next) break;
                cols[s].insertAdjacentHTML('beforeend', mini(next));
                if (colBottom(cols[s]) > h[1 - s] + 1) { cols[s].lastElementChild.remove(); break; }
                take([next]);
            }
        }
        pairs.push(box);
        balancePair(box);
    });
    // Resumos das chamadas: refeitos quando a largura muda ou as fontes terminam de carregar
    let balanceTimer = 0;
    const rebalance = () => { clearTimeout(balanceTimer); balanceTimer = setTimeout(() => pairs.forEach(balancePair), 150); };
    window.addEventListener('resize', rebalance);
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(rebalance);

    /* 7. Editorial e opinião */
    const editorial = fresh(all).find(n => n.kind === 'editorial');
    const columns = fresh(all).filter(n => n.kind === 'opiniao' || n.kind === 'analise').slice(0, 4);
    if (editorial || columns.length) {
        $('home-opinion').hidden = false;
        if (editorial) {
            take([editorial]);
            $('home-editorial').innerHTML = '<article class="editorial-card"><span class="kind-badge kind-editorial">Editorial do JB</span>' +
                '<h3><a href="' + esc(util.articleUrl(editorial)) + '">' + esc(editorial.title) + '</a></h3><p class="editorial-sub">' + esc(editorial.subtitle) + '</p>' +
                excerptHTML(editorial) + '<span class="meta-info">Posição institucional do jornal • ' + util.timeAgo(editorial.date) + '</span></article>';
            fitExcerpt($('home-editorial'));
        }
        take(columns);
        // Sem editorial, as colunas ocupam a largura toda; com 1 ou 2, uma embaixo da outra, na altura do editorial
        $('home-editorial').hidden = !editorial;
        $('home-columns-wrap').className = editorial ? 'col-lg-7' : 'col-12';
        $('home-columns').className = 'opinion-grid' + (columns.length > 2 || !editorial ? ' is-grid' : '');
        $('home-columns').innerHTML = columns.map(n => {
            const a = Authors.get(n.author) || { name: n.author, role: '' };
            return '<article class="column-card">' + util.avatarHTML({ name: a.name, avatar: a.avatar ? util.imgSrc({ image: a.avatar }) : '' }, 'avatar-md') +
                '<div><span class="kind-badge kind-' + esc(n.kind) + '">' + esc(util.kindLabel(n.kind)) + '</span><h3><a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a></h3>' +
                (n.subtitle ? '<p class="column-sub">' + esc(n.subtitle) + '</p>' : '') +
                '<a class="small fw-semibold" href="' + esc(util.authorUrl(a.name)) + '">' + esc(a.name) + '</a>' + (a.role ? '<span class="small d-block opacity-75">' + esc(a.role) + '</span>' : '') + '</div></article>';
        }).join('');
    }

    /* 8. Verificação de fatos */
    const checks = fresh(all).filter(n => n.kind === 'checagem').slice(0, 3);
    if (checks.length) { $('home-checks').hidden = false; $('home-checks-list').innerHTML = cards(take(checks)); }

    /* 9. Mais notícias: o que ainda não apareceu */
    const more = fresh(all).filter(isNews).slice(0, 6);
    $('feed-grid').innerHTML = cards(more);
    $('home-more').hidden = !more.length;

    /* De outras publicações (RSS aprovado por um administrador; só links para a origem) */
    if (JB.RSS) JB.RSS.items(8).then(items => {
        const list = (items || []).map(i => Object.assign(i, { href: util.safeUrl(i.link) })).filter(i => i.href);
        if (!list.length) return;
        $('home-rss-list').innerHTML = list.map(i => '<li><a href="' + esc(i.href) + '" rel="noopener noreferrer nofollow" target="_blank">' + esc(i.title) +
            '<span class="visually-hidden"> (abre o site de ' + esc(i.source || 'origem') + ' em outra aba)</span></a><span class="rss-meta">' + esc(i.source || '') +
            (i.date ? ' · ' + esc(util.fmtDate(i.date)) : '') + '</span></li>').join('');
        $('home-rss').hidden = false;
    }, () => { });

    /* Mais lidas */
    const top = JB.Views.top(5);
    const box = $('most-read');
    if (top.length) {
        box.hidden = false;
        $('most-read-list').innerHTML = top.map((n, i) =>
            '<li class="most-read-item"><span class="rank">' + (i + 1) + '</span><a href="' + esc(util.articleUrl(n)) + '">' + esc(n.title) + '</a></li>').join('');
    }
});
