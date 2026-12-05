/* Segurança da conta (seguranca.html): confirmar a idade (quem entrou pelo Google ou tinha conta
   antes da regra), digitar o código do app autenticador depois do login e ativar/remover a
   verificação em duas etapas (MFA, TOTP). Obrigatória para a equipe, opcional para leitores.
   Também: dispositivos conectados (encerrar sessões), códigos de recuperação de uso único
   (migração 17) e recuperação sem o app autenticador pelo e-mail + senha, com espera de 24 h e,
   para a equipe, aprovação de um administrador (migrações 12 e 17).
   Quem impõe as regras é o banco (my_role() e as funções da migração 12); aqui é só a interface. */
JB.authReady.then(function () {
    'use strict';
    const { Auth, util } = JB;
    const { esc } = util;
    const $ = id => document.getElementById(id);
    const next = (() => { const n = new URLSearchParams(location.search).get('next') || ''; return /^[\w-]+\.html(\?[\w=&%.~-]*)?$/.test(n) ? n : ''; })();   // mesma regra do auth.js: só páginas desta pasta
    $('sec-loading').hidden = true;
    if (!Auth.current()) { $('sec-guest').hidden = false; return; }
    $('sec-content').hidden = false;
    const msg = (t, type) => { const m = $('sec-msg'); m.className = 'alert alert-' + (type || 'success'); m.textContent = t; m.hidden = !t; };
    const busy = (btn, on) => { btn.disabled = on; };

    if (JB.mode === 'local') {
        $('sec-lead').textContent = 'No modo de demonstração local o login é simulado: não há verificação em duas etapas nem confirmação de idade no servidor.';
        return;
    }

    let enrolling = null;   // { id } da ativação em andamento
    async function render() {
        const me = Auth.current();
        if (!me) { location.href = '../index.html'; return; }
        const staff = util.isStaffRole(me.role), st = Auth.mfaState(), ageOk = Auth.ageOk();
        $('age-box').hidden = ageOk;
        $('mfa-challenge').hidden = !ageOk || st !== 'challenge';
        $('mfa-box').hidden = !ageOk || st === 'challenge';
        $('sec-lead').textContent = !ageOk ? 'Falta um passo para liberar sua conta.'
            : st === 'challenge' ? 'Confirme que é você para terminar de entrar.'
            : st === 'enroll' ? 'Como ' + util.roleLabel(me.role).toLowerCase() + ' do JB, você precisa ativar a verificação em duas etapas para usar o painel e as funções da redação.'
            : 'Sua conta está liberada.';
        if (!$('mfa-box').hidden) {
            $('mfa-intro').textContent = staff
                ? 'Obrigatória para a equipe da redação: sem ela o painel fica bloqueado. Você pode cadastrar mais de um aparelho (ex.: celular e reserva).'
                : 'Opcional para leitores, mas recomendada: depois de ativar, entrar na conta pede a senha e um código do seu celular.';
            const list = await Auth.mfaFactors();
            const fs = list || [];
            $('mfa-factors').innerHTML = list === null ? '<li class="text-danger small">Não foi possível carregar os aparelhos agora.</li>'
                : fs.map(f => '<li><span><strong>' + esc(f.name) + '</strong> <small class="opacity-75">ativado em ' + esc(new Date(f.created).toLocaleDateString('pt-BR')) + '</small></span>' +
                    '<button type="button" class="btn btn-sm btn-outline-primary" data-remove="' + esc(f.id) + '">Remover</button></li>').join('')
                || '<li class="small text-muted">Nenhum app autenticador ativo.</li>';
            $('mfa-start').textContent = fs.length ? 'Adicionar outro aparelho' : 'Ativar com um app autenticador';
            $('mfa-start').hidden = !!enrolling;
            if (fs.length && st === 'ok') paintCodes(); else $('codes-box').hidden = true;
        }
        $('sessions-box').hidden = st === 'challenge';
        if (!$('sessions-box').hidden) loadSessions();
        paintPending();
        const done = Auth.accountOk();
        $('sec-next').hidden = !(done && next);
        if (next) $('next-link').href = next;
        return done;
    }
    // Terminou um passo: se a conta ficou liberada e veio de outra página, volta para ela
    const advance = async okText => { msg(okText); if ((await render()) && next) setTimeout(() => { location.href = next; }, 900); };

    /* Idade */
    $('age-birth').max = new Date().toISOString().slice(0, 10);
    $('age-form').addEventListener('submit', async e => {
        e.preventDefault(); msg('');
        const btn = e.target.querySelector('button[type=submit]'); busy(btn, true);
        const r = await Auth.confirmAge(e.target.elements.birth.value);
        busy(btn, false);
        if (r.underage) {
            $('sec-content').innerHTML = '<div class="auth-card text-center"><h1 class="h4">Conta removida</h1><p>O Jornal Brasileiro aceita contas a partir de ' + JB.MIN_AGE + ' anos. Por isso sua conta e os dados dela foram apagados. Você continua podendo ler todas as notícias sem conta.</p><a class="btn btn-primary" href="../index.html">Ir para a capa</a></div>';
            return;
        }
        if (!r.ok) return msg(r.error, 'danger');
        advance('Idade confirmada.');
    });

    /* Código depois do login */
    $('challenge-form').addEventListener('submit', async e => {
        e.preventDefault(); msg('');
        const btn = e.target.querySelector('button[type=submit]'); busy(btn, true);
        const r = await Auth.mfaVerify(e.target.elements.code.value);
        busy(btn, false);
        if (!r.ok) { e.target.elements.code.select(); return msg(r.error, 'danger'); }
        e.target.reset();
        advance('Verificação concluída.');
    });
    $('challenge-logout').addEventListener('click', async () => { await Auth.logout(); location.replace('../index.html'); });

    /* Código de recuperação (na tela do código do app) */
    $('usecode-open').addEventListener('click', e => {
        const f = $('usecode-form'), open = f.hidden;
        f.hidden = !open; e.target.setAttribute('aria-expanded', String(open));
        if (open) $('usecode-code').focus();
    });
    $('usecode-form').addEventListener('submit', async e => {
        e.preventDefault(); msg('');
        const code = e.target.elements.code.value.trim();
        if (!/^[a-z0-9]{5}-?[a-z0-9]{5}$/i.test(code)) return msg('Digite o código no formato xxxxx-xxxxx.', 'danger');
        if (!confirm('Usar este código? O app autenticador será removido desta conta e os outros aparelhos serão desconectados.')) return;
        const btn = e.target.querySelector('button[type=submit]'); busy(btn, true);
        const r = await Auth.mfaUseCode(code);
        busy(btn, false);
        if (!r.ok) { e.target.elements.code.select(); return msg(r.error, 'danger'); }
        e.target.reset(); e.target.hidden = true;
        advance('Código aceito: o app autenticador foi removido e os outros aparelhos, desconectados. ' + (util.isStaffRole(Auth.current().role) ? 'Ative um app novo abaixo para voltar a usar o painel.' : 'Recomendamos ativar um app novo abaixo e gerar códigos novos.'));
    });

    /* Gerar códigos de recuperação (conta com app ativo, sessão com o código do app) */
    async function paintCodes() {
        const r = await Auth.mfaCodesStatus();
        if (!r.ok) { $('codes-box').hidden = !!r.missing; if (!r.missing) $('codes-status').textContent = r.error; return; }
        $('codes-box').hidden = false;
        $('codes-status').textContent = r.left > 0
            ? 'Você tem ' + r.left + (r.left === 1 ? ' código válido' : ' códigos válidos') + ' (gerados em ' + when(r.createdAt) + '). Gerar novos invalida os anteriores.'
            : r.total > 0 ? 'Seus códigos não valem mais (o app autenticador foi trocado depois que eles foram gerados). Gere novos.'
                : 'Você ainda não tem códigos. Gere e guarde: eles permitem entrar se você perder o celular, sem esperar 24 horas.';
        $('codes-generate').textContent = r.total > 0 ? 'Gerar novos códigos' : 'Gerar códigos de recuperação';
        $('codes-generate').dataset.had = r.left > 0 ? '1' : '';
    }
    let shownCodes = [];
    const hideCodes = () => { shownCodes = []; $('codes-list').innerHTML = ''; $('codes-show').hidden = true; };
    $('codes-generate').addEventListener('click', async e => {
        if (e.target.dataset.had && !confirm('Gerar 10 códigos novos? Os códigos atuais deixam de valer.')) return;
        msg(''); busy(e.target, true);
        const r = await Auth.mfaCodesGenerate();
        busy(e.target, false);
        if (!r.ok) return msg(r.error, 'danger');
        shownCodes = r.codes.slice();
        $('codes-list').innerHTML = shownCodes.map(c => '<li><code>' + esc(c) + '</code></li>').join('');
        $('codes-show').hidden = false;
        $('codes-show').scrollIntoView({ behavior: 'smooth', block: 'nearest' });
        paintCodes();
    });
    const codesText = () => 'Jornal Brasileiro (JB) — códigos de recuperação da verificação em duas etapas\n' + (Auth.current().email || '') + '\nGerados em ' + new Date().toLocaleString('pt-BR') +
        '\nCada código vale uma vez.\n\n' + shownCodes.join('\n') + '\n';
    $('codes-copy').addEventListener('click', async () => {
        try { await navigator.clipboard.writeText(codesText()); msg('Códigos copiados. Cole num lugar seguro.'); }
        catch (err) { msg('Não foi possível copiar: selecione os códigos e copie à mão.', 'warning'); }
    });
    $('codes-download').addEventListener('click', () => {
        const url = URL.createObjectURL(new Blob([codesText()], { type: 'text/plain;charset=utf-8' }));
        const a = document.createElement('a'); a.href = url; a.download = 'jb-codigos-de-recuperacao.txt';
        document.body.appendChild(a); a.click(); a.remove();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
    });
    $('codes-done').addEventListener('click', hideCodes);

    /* Ativar */
    $('mfa-start').addEventListener('click', async e => {
        msg(''); busy(e.target, true);
        const r = await Auth.mfaEnroll();
        busy(e.target, false);
        if (!r.ok) return msg(r.error, 'danger');
        enrolling = { id: r.id };
        $('mfa-qr').src = r.qr; $('mfa-qr').hidden = !r.qr;
        $('mfa-secret').textContent = r.secret;
        $('mfa-uri').href = /^otpauth:\/\//.test(r.uri || '') ? r.uri : '#';
        $('mfa-enroll').hidden = false; $('mfa-start').hidden = true;
        $('enroll-code').focus();
    });
    $('enroll-form').addEventListener('submit', async e => {
        e.preventDefault(); msg('');
        if (!enrolling) return;
        const btn = e.target.querySelector('button[type=submit]'); busy(btn, true);
        const r = await Auth.mfaVerify(e.target.elements.code.value, enrolling.id);
        busy(btn, false);
        if (!r.ok) { e.target.elements.code.select(); return msg(r.error, 'danger'); }
        enrolling = null; e.target.reset(); $('mfa-enroll').hidden = true; $('mfa-qr').removeAttribute('src'); $('mfa-secret').textContent = '';
        advance('Verificação em duas etapas ativada. A partir de agora, entrar na conta pede também o código do app.');
    });
    $('enroll-cancel').addEventListener('click', () => { enrolling = null; $('mfa-enroll').hidden = true; $('mfa-qr').removeAttribute('src'); $('mfa-secret').textContent = ''; render(); });

    /* Remover um aparelho */
    $('mfa-factors').addEventListener('click', async e => {
        const b = e.target.closest('[data-remove]'); if (!b) return;
        const me = Auth.current(), last = $('mfa-factors').querySelectorAll('[data-remove]').length === 1;
        const warn = last && util.isStaffRole(me.role) ? ' Como você é da equipe, o painel fica bloqueado até ativar de novo.' : '';
        if (!confirm('Remover este app autenticador?' + warn)) return;
        busy(b, true);
        const r = await Auth.mfaRemove(b.dataset.remove);
        if (!r.ok) { busy(b, false); return msg(r.error, 'danger'); }
        msg('Aparelho removido.'); render();
    });

    /* ---------- Dispositivos conectados ---------- */
    const device = util.deviceLabel;   // "Chrome no Windows" (User-Agent gravado pelo Supabase no login)
    const when = d => d ? new Date(d).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' }) : '';
    async function loadSessions() {
        const box = $('sessions-list');
        box.innerHTML = util.loadingHTML('Carregando dispositivos…');
        const r = await JB.Sessions.list();
        if (!r.ok) { box.innerHTML = '<p class="small text-muted mb-0">' + esc(r.error) + '</p>'; $('sessions-end-others').hidden = true; return; }
        const list = r.sessions;
        $('sessions-end-others').hidden = list.filter(x => !x.current).length === 0;
        box.innerHTML = '<ul class="session-list">' + list.map(x => '<li><span><span class="session-what">' + esc(device(x.userAgent)) + '</span>' +
            (x.current ? '<span class="session-current">este aparelho</span>' : '') +
            '<span class="session-meta d-block">Entrou em ' + esc(when(x.created)) + ' · último uso ' + esc(when(x.lastSeen)) + (x.network ? ' · rede ' + esc(x.network) : '') +
            (x.aal === 'aal2' ? ' · com código do app' : '') + '</span></span>' +
            (x.current ? '' : '<button type="button" class="btn btn-sm btn-outline-primary" data-end-session="' + esc(x.id) + '">Desconectar</button>') + '</li>').join('') + '</ul>';
    }
    $('sessions-list').addEventListener('click', async e => {
        const b = e.target.closest('[data-end-session]'); if (!b) return;
        busy(b, true);
        const r = await JB.Sessions.end(b.dataset.endSession);
        if (!r.ok) { busy(b, false); return msg(r.error, 'danger'); }
        msg('Aparelho desconectado. Ele precisa da senha (e do código do app) para entrar de novo.'); loadSessions();
    });
    $('sessions-end-others').addEventListener('click', async e => {
        if (!confirm('Desconectar todos os outros aparelhos e navegadores? Este continua conectado.')) return;
        busy(e.target, true);
        const r = await JB.Sessions.endOthers();
        busy(e.target, false);
        if (!r.ok) return msg(r.error, 'danger');
        msg(r.count === 1 ? '1 aparelho desconectado.' : r.count + ' aparelhos desconectados.'); loadSessions();
    });

    /* ---------- Recuperação sem o app autenticador (pelo e-mail) ---------- */
    const recMsg = (t, type) => { const m = $('recovery-msg'); m.className = 'alert small alert-' + (type || 'info'); m.textContent = t; m.hidden = !t; };
    let recCaptcha = null;
    function openRecovery() {
        $('recovery').hidden = false; $('recovery-open').setAttribute('aria-expanded', 'true');
        $('recovery-email').textContent = Auth.current().email || 'o e-mail da conta';
        if (!recCaptcha) recCaptcha = JB.Captcha.mount(document.querySelector('#recovery-send [data-captcha]'));
        $('recovery').scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
    $('recovery-open').addEventListener('click', openRecovery);
    $('recovery-send').addEventListener('submit', async e => {
        e.preventDefault(); recMsg('');
        const btn = e.target.querySelector('button[type=submit]'); busy(btn, true);
        const token = recCaptcha ? await recCaptcha.token() : '';
        if (JB.Captcha.enabled && !token) { busy(btn, false); return recMsg('Aguarde a verificação anti-robô terminar e tente de novo.', 'warning'); }
        const r = await Auth.sendEmailCode(Auth.current().email, token);
        busy(btn, false); if (recCaptcha) recCaptcha.reset();
        if (!r.ok) return recMsg(r.error, 'danger');
        $('recovery-code-form').hidden = false; $('recovery-code').focus();
        recMsg('Se o e-mail estiver certo, o código chega em alguns minutos (confira o spam). Ele vale por pouco tempo.', 'info');
    });
    $('recovery-code-form').addEventListener('submit', async e => {
        e.preventDefault(); recMsg('');
        const btn = e.target.querySelector('button[type=submit]'); busy(btn, true);
        const r = await Auth.verifyEmailCode(Auth.current().email, e.target.elements.code.value);
        busy(btn, false);
        if (!r.ok) { e.target.elements.code.select(); return recMsg(r.error, 'danger'); }
        e.target.reset(); e.target.hidden = true;
        recoveryStep();
    });
    // Depois do código do e-mail (ou do link do e-mail, ?recuperar=1): pedir, esperar ou concluir
    async function recoveryStep() {
        const box = $('recovery-step');
        box.hidden = false; box.innerHTML = util.loadingHTML('Conferindo o pedido…');
        const st = await Auth.mfaRecoveryStatus();
        if (st.error) { box.innerHTML = '<p class="small text-danger mb-0">' + esc(st.error) + '</p>'; return; }
        const form = $('recovery-request-form');
        if (!st.status) {
            box.innerHTML = '<p class="small mb-0">E-mail confirmado. Confirme a senha da conta para registrar o pedido e começar a espera de 24 horas.</p>';
            $('recovery-username').value = Auth.current().email || '';
            form.hidden = false; $('recovery-password').focus();
            return;
        }
        form.hidden = true;
        const ready = Date.parse(st.availableAt) <= Date.now(), waitingAdmin = st.needsApproval && !st.approvedAt;
        box.innerHTML = ready && !waitingAdmin
            ? '<p class="small">A espera terminou' + (st.needsApproval ? ' e um administrador aprovou o pedido' : '') + '. Ao concluir, o app autenticador é removido desta conta e os outros aparelhos são desconectados.</p><button type="button" class="btn btn-danger" id="recovery-complete">Remover o app autenticador e entrar</button>'
            : '<p class="small mb-0">Pedido registrado em ' + esc(when(st.requestedAt)) + '. ' +
                (waitingAdmin ? '<strong>Aguardando a aprovação de um administrador</strong> (ele vai confirmar com você por outro canal). ' : st.needsApproval ? 'Aprovado por um administrador. ' : '') +
                (ready ? 'Volte depois da aprovação, peça um código novo e conclua aqui.' : 'Volte a partir de <strong>' + esc(when(st.availableAt)) + '</strong>, peça um código novo e conclua aqui.') + '</p>';
    }
    $('recovery-request-form').addEventListener('submit', async e => {
        e.preventDefault(); recMsg('');
        const f = e.target, btn = f.querySelector('button[type=submit]');
        if (!f.elements.password.value) return recMsg('Digite a senha da conta.', 'danger');
        busy(btn, true);
        const r = await Auth.mfaRecoveryRequest(f.elements.password.value);
        busy(btn, false);
        if (!r.ok) { if (r.password) f.elements.password.select(); return recMsg(r.error, 'danger'); }
        f.reset(); f.hidden = true;
        recMsg(r.needsApproval
            ? 'Pedido registrado. Como você é da equipe, um administrador precisa aprovar; você e os administradores receberam um aviso.'
            : 'Pedido registrado. Você recebeu um aviso nos seus aparelhos.', 'success');
        recoveryStep(); paintPending();
    });
    $('recovery-step').addEventListener('click', async e => {
        const done = e.target.closest('#recovery-complete');
        if (done) {
            if (!confirm('Remover o app autenticador desta conta e desconectar os outros aparelhos?')) return;
            busy(done, true);
            const r = await Auth.mfaRecoveryComplete();
            if (!r.ok) { busy(done, false); return recMsg(r.error, 'danger'); }
            $('recovery').hidden = true;
            advance('Pronto: o app autenticador foi removido. ' + (util.isStaffRole(Auth.current().role) ? 'Ative um app novo abaixo para voltar a usar o painel.' : 'Recomendamos ativar um app novo abaixo.'));
        }
    });
    // Pedido pendente: aparece na tela do código (quem tem o app cancela entrando) e na de conta liberada
    async function paintPending() {
        const st = await Auth.mfaRecoveryStatus();
        const pending = st && st.status === 'pendente';
        const text = pending ? 'Há um pedido para remover o app autenticador desta conta (pode ser concluído a partir de ' + when(st.availableAt) +
            (st.needsApproval && !st.approvedAt ? ', se um administrador aprovar' : '') + '). ' : '';
        $('recovery-pending-challenge').hidden = !pending;
        if (pending) $('recovery-pending-challenge').textContent = text + 'Se não foi você, digite o código do app acima: isso cancela o pedido.';
        let ok = $('recovery-pending-ok');
        if (pending && Auth.mfaState() === 'ok') {
            if (!ok) { ok = document.createElement('div'); ok.id = 'recovery-pending-ok'; ok.className = 'alert alert-warning small'; ok.setAttribute('role', 'status'); $('mfa-box').prepend(ok); }
            ok.innerHTML = esc(text) + '<button type="button" class="btn btn-sm btn-dark ms-1" id="recovery-cancel">Cancelar o pedido</button>';
        } else if (ok) ok.remove();
    }
    document.addEventListener('click', async e => {
        const b = e.target.closest('#recovery-cancel'); if (!b) return;
        busy(b, true);
        const r = await Auth.mfaRecoveryCancel();
        if (!r.ok) { busy(b, false); return msg(r.error, 'danger'); }
        msg('Pedido de recuperação cancelado. Se não foi você, troque a senha em Minhas Informações.'); paintPending();
    });

    render().then(() => { if (new URLSearchParams(location.search).get('recuperar') === '1') { openRecovery(); $('recovery-send').hidden = true; recoveryStep(); } });
});
