-- =====================================================================
-- Jornal Brasileiro (JB) — Migração 17: códigos de recuperação do MFA e recuperação por e-mail mais dura
-- Rode no SQL Editor de um projeto que já tem as migrações 04 a 16. Idempotente (pode rodar de novo).
-- O mesmo conteúdo está no fim do 01_schema.sql (projeto novo).
--
-- O Supabase Auth não tem códigos de recuperação próprios (a documentação sugere um 2º app). Aqui:
--   * mfa_codes_generate(): com a sessão já confirmada pelo app (aal2), gera 10 códigos de uso único,
--     mostrados UMA vez. O banco guarda só o hash bcrypt (pgcrypto, custo 10). Gerar de novo
--     invalida os anteriores. Até 5 gerações por dia. Auditoria + aviso no sino/push.
--   * mfa_recovery_use_code(código): quem entrou com a senha (ou Google) mas perdeu o app digita um
--     código. Certo: o app é removido, as outras sessões caem, o conjunto de códigos acaba (gerar
--     novos depois de ativar um app novo), pedidos de recuperação por e-mail são cancelados,
--     auditoria e avisos (a pessoa; os administradores, se for da equipe). Errado: auditoria e,
--     depois de 5 erros em 1 hora, bloqueio por 1 hora e aviso à pessoa.
--     Um código só vale se foi gerado com um app que ainda está ativo (gerado depois dele): ao tirar
--     todos os apps e ativar outro, os códigos antigos param de valer.
--   * Recuperação pelo e-mail (migração 12) deixa de ser um atalho simples:
--       - exige também a SENHA da conta (conferida no banco contra auth.users; 5 erros/hora);
--         conta sem senha (só Google) não usa este caminho;
--       - não vale para quem tem códigos de recuperação válidos (use um código);
--       - para a equipe (jornalista, professor, coordenador, admin), além das 24 h, precisa da
--         aprovação de um administrador que não seja a própria pessoa (mfa_recovery_decide).
--         Admin sem outro admin: códigos de recuperação ou o SQL Editor do Supabase.
-- Nada existente é apagado; pedidos pendentes antigos continuam (sem exigência de aprovação).
-- =====================================================================

create table if not exists public.mfa_recovery_codes (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    code_hash text not null,
    created_at timestamptz not null default now()
);
create index if not exists mfa_recovery_codes_user_idx on public.mfa_recovery_codes (user_id);
alter table public.mfa_recovery_codes enable row level security;
revoke all on public.mfa_recovery_codes from public, anon, authenticated;   -- sem políticas: só as funções abaixo

alter table public.mfa_recoveries add column if not exists needs_approval boolean not null default false;
alter table public.mfa_recoveries add column if not exists approved_at timestamptz;
alter table public.mfa_recoveries add column if not exists approved_by uuid references auth.users (id) on delete set null;
alter table public.mfa_recoveries add column if not exists approved_by_name text not null default '';

-- Códigos válidos: gerados com um app que ainda está ativo
create or replace function public.mfa_codes_left(p_uid uuid)
returns integer
language sql stable security definer set search_path = public
as $$
    select count(*)::int from public.mfa_recovery_codes c
     where c.user_id = p_uid
       and exists (select 1 from auth.mfa_factors f where f.user_id = p_uid and f.status = 'verified' and f.created_at <= c.created_at);
$$;
revoke all on function public.mfa_codes_left(uuid) from public, anon, authenticated;

create or replace function public.mfa_codes_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
    select jsonb_build_object('left', public.mfa_codes_left(auth.uid()),
                              'total', (select count(*) from public.mfa_recovery_codes c where c.user_id = auth.uid()),
                              'created_at', (select max(c.created_at) from public.mfa_recovery_codes c where c.user_id = auth.uid()));
$$;

create or replace function public.mfa_codes_generate()
returns text[]
language plpgsql security definer set search_path = public
as $$
declare
    uid uuid := auth.uid();
    alphabet constant text := 'abcdefghjkmnpqrstuvwxyz123456789';   -- 32 sinais, sem i, l, o, 0
    codes text[] := '{}';
    b bytea;
    c text;
begin
    if uid is null or not public.session_alive() or coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then
        raise exception 'confirme o código do app autenticador antes de gerar códigos' using errcode = '42501';
    end if;
    if not exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified') then
        raise exception 'ative um app autenticador antes de gerar códigos' using errcode = '22023';
    end if;
    if (select count(*) from public.audit_log a where a.actor_id = uid and a.action = 'account.mfa.codes_generated'
          and a.at > now() - interval '1 day') >= 5 then
        raise exception 'limite de 5 gerações por dia atingido; tente amanhã' using errcode = '54000';
    end if;
    delete from public.mfa_recovery_codes where user_id = uid;
    for i in 1..10 loop
        b := extensions.gen_random_bytes(10);
        c := '';
        for j in 0..9 loop
            c := c || substr(alphabet, (get_byte(b, j) % 32) + 1, 1);   -- 256 é múltiplo de 32: sem viés
        end loop;
        insert into public.mfa_recovery_codes (user_id, code_hash) values (uid, extensions.crypt(c, extensions.gen_salt('bf', 10)));
        codes := codes || (substr(c, 1, 5) || '-' || substr(c, 6, 5));
    end loop;
    perform public.audit('account.mfa.codes_generated', 'profile', uid::text, '', jsonb_build_object('count', 10));
    perform public.notify_users(array[uid], 'security', 'Códigos de recuperação gerados',
        'Você gerou 10 códigos de recuperação da verificação em duas etapas; os anteriores deixaram de valer. Se não foi você, troque a senha e gere códigos novos.',
        'pages/seguranca.html', null);
    return codes;
end;
$$;

create or replace function public.mfa_recovery_use_code(p_code text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
    uid uuid := auth.uid();
    norm text := lower(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
    fails int;
    hit bigint;
    staff boolean;
begin
    if uid is null or not public.session_alive() then
        raise exception 'entre na conta com a sua senha antes de usar um código' using errcode = '42501';
    end if;
    if not exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified') then
        raise exception 'esta conta não tem app autenticador ativo' using errcode = '22023';
    end if;
    select count(*) into fails from public.audit_log a
     where a.actor_id = uid and a.action = 'account.mfa.code_failed' and a.at > now() - interval '1 hour';
    if fails >= 5 then
        return jsonb_build_object('ok', false, 'locked', true);
    end if;
    if char_length(norm) = 10 then
        select c.id into hit from public.mfa_recovery_codes c
         where c.user_id = uid
           and exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified' and f.created_at <= c.created_at)
           and c.code_hash = extensions.crypt(norm, c.code_hash)
         limit 1;
    end if;
    if hit is null then
        perform public.audit('account.mfa.code_failed', 'profile', uid::text, '', '{}'::jsonb);
        if fails + 1 >= 5 then
            perform public.notify_users(array[uid], 'security', 'Tentativas erradas de código de recuperação',
                'Alguém errou 5 vezes um código de recuperação da sua conta; novas tentativas ficam bloqueadas por 1 hora. Se não foi você, troque a senha.',
                'pages/seguranca.html', null);
        end if;
        return jsonb_build_object('ok', false, 'left', greatest(0, 4 - fails));
    end if;
    delete from public.mfa_recovery_codes where user_id = uid;
    delete from auth.mfa_factors where user_id = uid;
    delete from auth.sessions where user_id = uid and id is distinct from nullif(auth.jwt() ->> 'session_id', '')::uuid;
    update public.mfa_recoveries set status = 'cancelada', closed_at = now() where user_id = uid and status = 'pendente';
    perform public.audit('account.mfa.recovered_code', 'profile', uid::text, '', '{}'::jsonb);
    perform public.notify_users(array[uid], 'security', 'Verificação em duas etapas removida com um código',
        'Um código de recuperação foi usado: o app autenticador foi removido e os outros aparelhos, desconectados. Ative um app novo e gere códigos novos em Segurança da conta.',
        'pages/seguranca.html', null);
    select p.role in ('admin', 'coordenador', 'jornalista', 'professor') into staff from public.profiles p where p.id = uid;
    if coalesce(staff, false) then
        perform public.notify_admins('MFA removido com código de recuperação (equipe)',
            coalesce((select left(p.name, 80) from public.profiles p where p.id = uid), '') || ' usou um código de recuperação; o painel fica bloqueado até ativar um app novo.',
            'pages/admin-usuarios.html');
    end if;
    return jsonb_build_object('ok', true);
end;
$$;

-- ---------- Recuperação pelo e-mail (substitui a da migração 12) ----------
create or replace function public.mfa_recovery_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
    select coalesce((select jsonb_build_object('status', r.status, 'requested_at', r.requested_at, 'available_at', r.available_at,
                                               'needs_approval', r.needs_approval, 'approved_at', r.approved_at)
                       from public.mfa_recoveries r
                      where r.user_id = auth.uid() and r.status = 'pendente'
                      order by r.requested_at desc limit 1), '{}'::jsonb);
$$;

-- A assinatura sem parâmetros sai: com as duas, a chamada sem argumentos ficaria ambígua
drop function if exists public.mfa_recovery_request();
create or replace function public.mfa_recovery_request(p_password text default null)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
    uid uuid := auth.uid();
    staff boolean;
    pend public.mfa_recoveries;
    enc text;
    fails int;
begin
    if uid is null or not public.session_alive() or not public.email_proof_recent() then
        raise exception 'confirme o código enviado ao seu e-mail' using errcode = '42501';
    end if;
    if not exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified') then
        raise exception 'esta conta não tem app autenticador ativo' using errcode = '22023';
    end if;
    select * into pend from public.mfa_recoveries where user_id = uid and status = 'pendente' order by requested_at desc limit 1;
    if found then
        return jsonb_build_object('status', pend.status, 'requested_at', pend.requested_at, 'available_at', pend.available_at,
                                  'needs_approval', pend.needs_approval, 'approved_at', pend.approved_at);
    end if;
    if public.mfa_codes_left(uid) > 0 then
        raise exception 'esta conta tem códigos de recuperação: use um deles na tela do código do app' using errcode = '22023';
    end if;
    select count(*) into fails from public.audit_log a
     where a.actor_id = uid and a.action = 'account.mfa.recovery_password_failed' and a.at > now() - interval '1 hour';
    if fails >= 5 then
        raise exception 'muitas tentativas com a senha errada; espere uma hora' using errcode = '54000';
    end if;
    select u.encrypted_password into enc from auth.users u where u.id = uid;
    if coalesce(enc, '') = '' then
        raise exception 'esta conta não tem senha (entra pelo Google): use um código de recuperação ou fale com a administração' using errcode = '22023';
    end if;
    if enc !~ '^\$2[aby]\$' then   -- só bcrypt (o formato do Supabase Auth); outro formato não é conferido aqui
        raise exception 'não foi possível conferir a senha desta conta: use um código de recuperação ou fale com a administração' using errcode = '22023';
    end if;
    if p_password is null or extensions.crypt(p_password, enc) <> enc then
        perform public.audit('account.mfa.recovery_password_failed', 'profile', uid::text, '', '{}'::jsonb);
        return jsonb_build_object('error', 'senha');
    end if;
    if (select count(*) from public.mfa_recoveries where user_id = uid and requested_at > now() - interval '30 days') >= 3 then
        raise exception 'limite de pedidos de recuperação atingido; fale com a redação' using errcode = '54000';
    end if;
    select p.role in ('admin', 'coordenador', 'jornalista', 'professor') into staff from public.profiles p where p.id = uid;
    staff := coalesce(staff, false);
    insert into public.mfa_recoveries (user_id, available_at, needs_approval) values (uid, now() + interval '24 hours', staff) returning * into pend;
    perform public.audit('account.mfa.recovery_requested', 'profile', uid::text, '', jsonb_build_object('needs_approval', staff));
    perform public.notify_users(array[uid], 'security', 'Pedido de recuperação da verificação em duas etapas',
        'Alguém pediu para remover o app autenticador da sua conta (com o e-mail e a senha). Se não foi você, entre com o código do app para cancelar e troque a senha.',
        'pages/seguranca.html', null);
    if staff then
        perform public.notify_admins('Recuperação de MFA da equipe aguardando aprovação',
            coalesce((select left(p.name, 80) from public.profiles p where p.id = uid), '') || ' pediu para remover o app autenticador. Confira com a pessoa por outro canal antes de aprovar em Contas e banimentos.',
            'pages/admin-usuarios.html');
    end if;
    return jsonb_build_object('status', pend.status, 'requested_at', pend.requested_at, 'available_at', pend.available_at,
                              'needs_approval', pend.needs_approval, 'approved_at', pend.approved_at);
end;
$$;

create or replace function public.mfa_recovery_complete()
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
    uid uuid := auth.uid();
    rec public.mfa_recoveries;
    staff boolean;
begin
    if uid is null or not public.session_alive() or not public.email_proof_recent() then
        raise exception 'confirme o código enviado ao seu e-mail' using errcode = '42501';
    end if;
    select r.* into rec from public.mfa_recoveries r
     where r.user_id = uid and r.status = 'pendente' and r.available_at <= now()
     order by r.requested_at desc limit 1 for update;
    if rec.id is null then
        raise exception 'nenhum pedido de recuperação pronto' using errcode = '22023';
    end if;
    if rec.needs_approval and rec.approved_at is null then
        raise exception 'o pedido ainda aguarda a aprovação de um administrador' using errcode = '42501';
    end if;
    delete from public.mfa_recovery_codes where user_id = uid;
    delete from auth.mfa_factors where user_id = uid;
    delete from auth.sessions where user_id = uid and id is distinct from nullif(auth.jwt() ->> 'session_id', '')::uuid;
    update public.mfa_recoveries set status = 'concluida', closed_at = now() where id = rec.id;
    perform public.audit('account.mfa.recovered', 'profile', uid::text, '', jsonb_build_object('approved_by', rec.approved_by_name));
    perform public.notify_users(array[uid], 'security', 'Verificação em duas etapas removida',
        'O app autenticador foi removido pela recuperação por e-mail e os outros aparelhos foram desconectados. Configure um app de novo em Segurança da conta.',
        'pages/seguranca.html', null);
    select p.role in ('admin', 'coordenador', 'jornalista', 'professor') into staff from public.profiles p where p.id = uid;
    if coalesce(staff, false) then
        perform public.notify_admins('MFA removido por recuperação (equipe)',
            coalesce((select left(p.name, 80) from public.profiles p where p.id = uid), '') || ' recuperou o acesso pelo e-mail; o painel fica bloqueado até configurar um app novo.',
            'pages/admin-usuarios.html');
    end if;
    return true;
end;
$$;

-- Administrador aprova ou recusa o pedido de alguém da equipe (nunca o próprio)
create or replace function public.mfa_recovery_decide(p_id bigint, p_approve boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare
    rec public.mfa_recoveries;
    who text := coalesce((select p.name from public.profiles p where p.id = auth.uid()), '');
begin
    if not public.is_admin() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    select * into rec from public.mfa_recoveries where id = p_id and status = 'pendente' for update;
    if rec.id is null then
        raise exception 'pedido não encontrado ou já encerrado' using errcode = '22023';
    end if;
    if rec.user_id = auth.uid() then
        raise exception 'você não pode decidir o próprio pedido' using errcode = '42501';
    end if;
    if p_approve then
        if not rec.needs_approval or rec.approved_at is not null then
            raise exception 'este pedido não precisa de aprovação' using errcode = '22023';
        end if;
        update public.mfa_recoveries set approved_at = now(), approved_by = auth.uid(), approved_by_name = left(who, 120) where id = rec.id;
        perform public.audit('account.mfa.recovery_approved', 'profile', rec.user_id::text,
                             coalesce((select p.name from public.profiles p where p.id = rec.user_id), ''), '{}'::jsonb);
        perform public.notify_users(array[rec.user_id], 'security', 'Recuperação aprovada',
            'Um administrador aprovou o pedido para remover o app autenticador. Conclua em Segurança da conta a partir de '
            || to_char(rec.available_at at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI') || '.',
            'pages/seguranca.html', null);
    else
        update public.mfa_recoveries set status = 'cancelada', closed_at = now() where id = rec.id;
        perform public.audit('account.mfa.recovery_rejected', 'profile', rec.user_id::text,
                             coalesce((select p.name from public.profiles p where p.id = rec.user_id), ''), '{}'::jsonb);
        perform public.notify_users(array[rec.user_id], 'security', 'Recuperação recusada',
            'Um administrador recusou o pedido para remover o app autenticador da sua conta. Se foi você, fale com a administração.',
            'pages/seguranca.html', null);
    end if;
end;
$$;

-- Sair do MFA de vez (último app removido) apaga os códigos, que não serviriam mais
create or replace function public.log_account_event(p_action text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
    if auth.uid() is null or p_action not in ('login', 'mfa.enabled', 'mfa.disabled', 'mfa.verified', 'password.changed') then
        raise exception 'evento inválido' using errcode = '22023';
    end if;
    if p_action = 'mfa.verified' and coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2' then
        update public.mfa_recoveries set status = 'cancelada', closed_at = now() where user_id = auth.uid() and status = 'pendente';
    end if;
    if p_action = 'mfa.disabled' and not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') then
        delete from public.mfa_recovery_codes where user_id = auth.uid();
    end if;
    if (select count(*) from public.audit_log where actor_id = auth.uid() and at > now() - interval '10 minutes') >= 30 then
        return;
    end if;
    perform public.audit('account.' || p_action, 'profile', auth.uid()::text, '', jsonb_build_object('aal', coalesce(auth.jwt() ->> 'aal', 'aal1')));
end;
$$;

-- Detalhe da conta no painel: o pedido de recuperação traz id, aprovação e se há códigos
create or replace function public.admin_user_detail(p_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare adm boolean := public.is_admin();
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'sessions', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'created_at', s.created_at,
                    'last_seen', greatest(s.created_at, s.updated_at, s.refreshed_at at time zone 'UTC'),
                    'user_agent', left(coalesce(s.user_agent, ''), 300), 'aal', s.aal::text,
                    'network', case when adm then coalesce(host(s.ip), '') else public.mask_ip(s.ip) end) order by s.created_at desc)
                  from auth.sessions s where s.user_id = p_id and (s.not_after is null or s.not_after > now())), '[]'::jsonb),
        'bans', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'reason', b.reason, 'created_at', b.created_at, 'by', b.created_by_name,
                    'expires_at', b.expires_at, 'revoked_at', b.revoked_at, 'revoked_by', b.revoked_by_name, 'revoke_reason', b.revoke_reason) order by b.created_at desc)
                  from public.account_bans b where b.user_id = p_id), '[]'::jsonb),
        'history', coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'action', a.action, 'actor', a.actor_name, 'label', a.target_label, 'details', a.details) order by a.at desc)
                  from (select * from public.audit_log a where a.target_id = p_id::text or a.actor_id = p_id order by a.at desc limit 40) a), '[]'::jsonb),
        'recovery', coalesce((select jsonb_build_object('id', r.id, 'status', r.status, 'requested_at', r.requested_at, 'available_at', r.available_at,
                                                        'needs_approval', r.needs_approval, 'approved_at', r.approved_at, 'approved_by', r.approved_by_name)
                  from public.mfa_recoveries r where r.user_id = p_id order by r.requested_at desc limit 1), '{}'::jsonb),
        'mfa_codes', public.mfa_codes_left(p_id)
    );
end;
$$;

revoke all on function public.mfa_codes_status() from public, anon;
revoke all on function public.mfa_codes_generate() from public, anon;
revoke all on function public.mfa_recovery_use_code(text) from public, anon;
revoke all on function public.mfa_recovery_request(text) from public, anon;
revoke all on function public.mfa_recovery_decide(bigint, boolean) from public, anon;
grant execute on function public.mfa_codes_status(), public.mfa_codes_generate(), public.mfa_recovery_use_code(text),
    public.mfa_recovery_request(text), public.mfa_recovery_decide(bigint, boolean) to authenticated;
-- mfa_recovery_status, mfa_recovery_complete, log_account_event e admin_user_detail mantêm os privilégios (create or replace)
