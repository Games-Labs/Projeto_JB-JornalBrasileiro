-- =====================================================================
-- Jornal Brasileiro (JB) — Migração 12: contas, moderação e configurações do site
-- Rode no SQL Editor de um projeto que já tem as migrações 04 a 11. Idempotente (pode rodar de novo).
-- O mesmo conteúdo está no fim do 01_schema.sql (projeto novo).
--
-- 1. Dispositivos conectados: cada pessoa vê e encerra as próprias sessões (auth.sessions).
-- 2. my_role() só vale enquanto a sessão existir, sem banimento ativo e fora de rede bloqueada:
--    encerrar uma sessão, banir ou bloquear corta os poderes NA HORA (não espera o token vencer).
-- 3. Recuperação sem o app autenticador: pedido com o código do e-mail, espera de 24 h (o dono é
--    avisado e cancela entrando com o app), depois o app é removido e precisa ser configurado de novo.
-- 4. Contas e banimentos (painel): lista paginada no servidor, banimento por conta (temporário ou
--    permanente, revoga as sessões) e bloqueio complementar de rede (só admin, sempre com prazo).
-- 5. CAPTCHA (Turnstile) conferido no servidor para comentários e denúncias: a Function /api/verify
--    valida o token e libera UM envio; o banco recusa o envio sem essa liberação. Só passa a valer
--    quando o segredo jb_captcha_hook_secret existir no Vault (o site continua funcionando antes).
-- 6. Aparência do site (admin): mostrar/ocultar o JB Educa, decorações temáticas e mensagem, com
--    agenda de início e fim. Só texto (sem HTML).
-- 7. Integrações RSS: fontes externas só entram com aprovação de um administrador; os itens são
--    só título, resumo em texto e link para a publicação original.
-- =====================================================================

-- ---------- 0. Funções de apoio ----------
-- Sessão atual ainda existe (não foi encerrada pelo dono, por banimento ou por bloqueio de rede)
create or replace function public.session_alive()
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from auth.sessions s
                    where s.id = nullif((select auth.jwt()) ->> 'session_id', '')::uuid
                      and s.user_id = (select auth.uid())
                      and (s.not_after is null or s.not_after > now()));
$$;

-- Endereço mascarado para exibir (o endereço completo só aparece para administradores)
create or replace function public.mask_ip(p inet)
returns text
language sql immutable set search_path = ''
as $$
    select case when p is null then ''
                when family(p) = 4 then split_part(host(p), '.', 1) || '.' || split_part(host(p), '.', 2) || '.x.x'
                else split_part(host(p), ':', 1) || ':' || split_part(host(p), ':', 2) || ':…' end;
$$;

-- ---------- 4a. Tabelas de moderação (antes do my_role, que consulta as duas) ----------
create table if not exists public.account_bans (
    id              bigint generated always as identity primary key,
    user_id         uuid references auth.users (id) on delete set null,
    user_label      text not null default '' check (char_length(user_label) <= 200),
    reason          text not null check (char_length(reason) between 3 and 500),
    created_at      timestamptz not null default now(),
    created_by      uuid references public.profiles (id) on delete set null,
    created_by_name text not null default '' check (char_length(created_by_name) <= 200),
    expires_at      timestamptz,
    revoked_at      timestamptz,
    revoked_by_name text not null default '' check (char_length(revoked_by_name) <= 200),
    revoke_reason   text not null default '' check (char_length(revoke_reason) <= 500)
);
create index if not exists account_bans_user_idx on public.account_bans (user_id, created_at desc);
alter table public.account_bans enable row level security;
revoke all on public.account_bans from anon, authenticated;
grant select on public.account_bans to authenticated;
drop policy if exists "bans: editor le" on public.account_bans;
create policy "bans: editor le" on public.account_bans for select to authenticated using ((select public.is_editor()));

-- Bloqueio de rede: complemento da moderação por conta, nunca o único meio. Sempre com prazo (redes de
-- escola, operadoras e VPNs são compartilhadas e os endereços mudam). Só administradores veem.
create table if not exists public.ip_blocks (
    id              bigint generated always as identity primary key,
    network         cidr not null,
    reason          text not null check (char_length(reason) between 3 and 500),
    source_user     uuid references auth.users (id) on delete set null,
    created_at      timestamptz not null default now(),
    created_by_name text not null default '' check (char_length(created_by_name) <= 200),
    expires_at      timestamptz not null,
    revoked_at      timestamptz,
    revoked_by_name text not null default '' check (char_length(revoked_by_name) <= 200),
    revoke_reason   text not null default '' check (char_length(revoke_reason) <= 500)
);
create index if not exists ip_blocks_active_idx on public.ip_blocks (expires_at) where revoked_at is null;
alter table public.ip_blocks enable row level security;
revoke all on public.ip_blocks from anon, authenticated;
grant select on public.ip_blocks to authenticated;
drop policy if exists "ip_blocks: admin le" on public.ip_blocks;
create policy "ip_blocks: admin le" on public.ip_blocks for select to authenticated using ((select public.is_admin()));

-- A rede da sessão atual (endereço gravado pelo Supabase Auth no login, não um cabeçalho do navegador) está bloqueada?
create or replace function public.session_network_blocked()
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from auth.sessions s
                     join public.ip_blocks b on s.ip <<= b.network
                    where s.id = nullif((select auth.jwt()) ->> 'session_id', '')::uuid
                      and b.revoked_at is null and b.expires_at > now());
$$;

-- ---------- 2. Cargo efetivo ----------
-- Igual ao da migração 08 (idade confirmada + MFA) e mais: a sessão precisa existir, a conta não pode
-- ter banimento ativo e (exceto administradores) a rede da sessão não pode estar bloqueada.
create or replace function public.my_role()
returns text
language sql stable security definer set search_path = public
as $$
    select p.role from public.profiles p
     where p.id = (select auth.uid())
       and p.age_verified_at is not null
       and (coalesce((select auth.jwt() ->> 'aal'), 'aal1') = 'aal2'
            or (p.role = 'leitor'
                and not exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status = 'verified')))
       and public.session_alive()
       and not exists (select 1 from public.account_bans b where b.user_id = p.id and b.revoked_at is null and (b.expires_at is null or b.expires_at > now()))
       and (p.role = 'admin' or not public.session_network_blocked());
$$;

-- Sessão confiável para mexer na própria segurança: existe e, se a conta tem MFA, passou pelo código (aal2)
create or replace function public.session_trusted()
returns boolean
language sql stable security definer set search_path = public
as $$
    select (select auth.uid()) is not null and public.session_alive()
       and (coalesce((select auth.jwt() ->> 'aal'), 'aal1') = 'aal2'
            or not exists (select 1 from auth.mfa_factors f where f.user_id = (select auth.uid()) and f.status = 'verified'));
$$;

-- ---------- 1. Dispositivos conectados ----------
create or replace function public.my_sessions()
returns table (id uuid, created_at timestamptz, last_seen timestamptz, user_agent text, network text, aal text, current boolean)
language plpgsql stable security definer set search_path = public
as $$
declare cur uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid;
begin
    if not public.session_trusted() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query
        select s.id, s.created_at,
               greatest(s.created_at, s.updated_at, s.refreshed_at at time zone 'UTC'),
               left(coalesce(s.user_agent, ''), 300), public.mask_ip(s.ip), s.aal::text, s.id = cur
          from auth.sessions s
         where s.user_id = auth.uid() and (s.not_after is null or s.not_after > now())
         order by (s.id = cur) desc, greatest(s.created_at, s.updated_at, s.refreshed_at at time zone 'UTC') desc
         limit 50;
end;
$$;

-- Encerra uma sessão da própria conta (o aparelho perde o acesso: não renova o login e o banco recusa na hora)
create or replace function public.end_session(p_id uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
    if not public.session_trusted() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_id = nullif(auth.jwt() ->> 'session_id', '')::uuid then
        raise exception 'para encerrar esta sessão use Sair' using errcode = '22023';
    end if;
    delete from auth.sessions where id = p_id and user_id = auth.uid();
    get diagnostics n = row_count;
    if n > 0 then
        perform public.audit('account.session_ended', 'profile', auth.uid()::text, '', '{}'::jsonb);
    end if;
    return n > 0;
end;
$$;

create or replace function public.end_other_sessions()
returns int
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
    if not public.session_trusted() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    delete from auth.sessions where user_id = auth.uid() and id is distinct from nullif(auth.jwt() ->> 'session_id', '')::uuid;
    get diagnostics n = row_count;
    perform public.audit('account.sessions_ended', 'profile', auth.uid()::text, '', jsonb_build_object('count', n));
    return n;
end;
$$;

-- ---------- 3. Recuperação sem o app autenticador ----------
create table if not exists public.mfa_recoveries (
    id           bigint generated always as identity primary key,
    user_id      uuid not null references auth.users (id) on delete cascade,
    requested_at timestamptz not null default now(),
    available_at timestamptz not null,
    status       text not null default 'pendente' check (status in ('pendente', 'concluida', 'cancelada')),
    closed_at    timestamptz
);
create index if not exists mfa_recoveries_user_idx on public.mfa_recoveries (user_id, requested_at desc);
alter table public.mfa_recoveries enable row level security;
revoke all on public.mfa_recoveries from anon, authenticated;   -- só pelas funções abaixo

-- A sessão atual foi aberta pelo código (ou link) enviado ao e-mail da conta há menos de 15 minutos
create or replace function public.email_proof_recent()
returns boolean
language sql stable set search_path = ''
as $$
    select exists (select 1 from jsonb_array_elements(coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)) a
                    where a ->> 'method' in ('otp', 'magiclink')
                      and (a ->> 'timestamp') ~ '^\d{9,11}$'
                      and to_timestamp((a ->> 'timestamp')::bigint) > now() - interval '15 minutes');
$$;

create or replace function public.mfa_recovery_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
    select coalesce((select jsonb_build_object('status', r.status, 'requested_at', r.requested_at, 'available_at', r.available_at)
                       from public.mfa_recoveries r
                      where r.user_id = auth.uid() and r.status = 'pendente'
                      order by r.requested_at desc limit 1), '{}'::jsonb);
$$;

-- Passo 1: pedido (sessão aberta pelo código do e-mail). Começa a espera de 24 h e avisa o dono em todos
-- os aparelhos (sino e push): se não foi ele, basta entrar com o app autenticador para cancelar.
create or replace function public.mfa_recovery_request()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
    uid uuid := auth.uid();
    staff boolean;
    pend public.mfa_recoveries;
begin
    if uid is null or not public.session_alive() or not public.email_proof_recent() then
        raise exception 'confirme o código enviado ao seu e-mail' using errcode = '42501';
    end if;
    if not exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified') then
        raise exception 'esta conta não tem app autenticador ativo' using errcode = '22023';
    end if;
    select * into pend from public.mfa_recoveries where user_id = uid and status = 'pendente' order by requested_at desc limit 1;
    if found then
        return jsonb_build_object('status', pend.status, 'requested_at', pend.requested_at, 'available_at', pend.available_at);
    end if;
    if (select count(*) from public.mfa_recoveries where user_id = uid and requested_at > now() - interval '30 days') >= 3 then
        raise exception 'limite de pedidos de recuperação atingido; fale com a redação' using errcode = '54000';
    end if;
    insert into public.mfa_recoveries (user_id, available_at) values (uid, now() + interval '24 hours') returning * into pend;
    perform public.audit('account.mfa.recovery_requested', 'profile', uid::text, '', '{}'::jsonb);
    perform public.notify_users(array[uid], 'security', 'Pedido de recuperação da verificação em duas etapas',
        'Alguém pediu para remover o app autenticador da sua conta. Se não foi você, entre com o código do app para cancelar e troque a senha.',
        'pages/seguranca.html', null);
    select p.role in ('admin', 'coordenador', 'jornalista', 'professor') into staff from public.profiles p where p.id = uid;
    if coalesce(staff, false) then
        perform public.notify_admins('Recuperação de MFA pedida por alguém da equipe',
            coalesce((select left(p.name, 80) from public.profiles p where p.id = uid), '') || ': o app autenticador será removido em 24 h se o pedido não for cancelado.',
            'pages/admin-usuarios.html');
    end if;
    return jsonb_build_object('status', pend.status, 'requested_at', pend.requested_at, 'available_at', pend.available_at);
end;
$$;

create or replace function public.mfa_recovery_cancel()
returns boolean
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
    if auth.uid() is null or not public.session_alive() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    update public.mfa_recoveries set status = 'cancelada', closed_at = now() where user_id = auth.uid() and status = 'pendente';
    get diagnostics n = row_count;
    if n > 0 then
        perform public.audit('account.mfa.recovery_cancelled', 'profile', auth.uid()::text, '', '{}'::jsonb);
    end if;
    return n > 0;
end;
$$;

-- Passo 2 (depois das 24 h, com um código do e-mail novo): remove os apps autenticadores e encerra as
-- outras sessões. A equipe fica sem os poderes da redação até configurar um app de novo.
create or replace function public.mfa_recovery_complete()
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
    uid uuid := auth.uid();
    rid bigint;
    staff boolean;
begin
    if uid is null or not public.session_alive() or not public.email_proof_recent() then
        raise exception 'confirme o código enviado ao seu e-mail' using errcode = '42501';
    end if;
    select r.id into rid from public.mfa_recoveries r
     where r.user_id = uid and r.status = 'pendente' and r.available_at <= now()
     order by r.requested_at desc limit 1 for update;
    if rid is null then
        raise exception 'nenhum pedido de recuperação pronto' using errcode = '22023';
    end if;
    delete from auth.mfa_factors where user_id = uid;
    delete from auth.sessions where user_id = uid and id is distinct from nullif(auth.jwt() ->> 'session_id', '')::uuid;
    update public.mfa_recoveries set status = 'concluida', closed_at = now() where id = rid;
    perform public.audit('account.mfa.recovered', 'profile', uid::text, '', '{}'::jsonb);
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

-- Entrar com o código do app cancela um pedido de recuperação pendente (quem tem o app não precisa dele)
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
    if (select count(*) from public.audit_log where actor_id = auth.uid() and at > now() - interval '10 minutes') >= 30 then
        return;
    end if;
    perform public.audit('account.' || p_action, 'profile', auth.uid()::text, '', jsonb_build_object('aal', coalesce(auth.jwt() ->> 'aal', 'aal1')));
end;
$$;

-- ---------- 4b. Contas e banimentos (painel) ----------
-- Lista paginada no servidor. Filtros: '' (todas), equipe, leitores, banidos, sem_idade, sem_mfa (equipe sem MFA).
create or replace function public.admin_users(p_query text default '', p_filter text default '', p_limit int default 25, p_offset int default 0)
returns table (id uuid, name text, email text, role text, created_at timestamptz, last_sign_in_at timestamptz, age_ok boolean, mfa boolean,
               badges text[], sessions int, ban_id bigint, ban_until timestamptz, ban_reason text, total bigint)
language plpgsql stable security definer set search_path = public
as $$
declare q text := '%' || replace(replace(replace(coalesce(trim(p_query), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query
        with base as (
            select p.id, p.name, u.email::text as email, p.role, p.created_at, u.last_sign_in_at, p.age_verified_at is not null as age_ok,
                   exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status = 'verified') as mfa,
                   p.badges,
                   (select count(*)::int from auth.sessions s where s.user_id = p.id and (s.not_after is null or s.not_after > now())) as sessions,
                   b.id as ban_id, b.expires_at as ban_until, b.reason as ban_reason
              from public.profiles p
              join auth.users u on u.id = p.id
              left join lateral (select x.id, x.expires_at, x.reason from public.account_bans x
                                  where x.user_id = p.id and x.revoked_at is null and (x.expires_at is null or x.expires_at > now())
                                  order by x.created_at desc limit 1) b on true
             where (p.name ilike q or u.email ilike q or p.id::text = trim(coalesce(p_query, '')))
        )
        select b.*, count(*) over () as total
          from base b
         where case coalesce(p_filter, '')
                   when 'equipe' then b.role in ('admin', 'coordenador', 'jornalista', 'professor')
                   when 'leitores' then b.role = 'leitor'
                   when 'banidos' then b.ban_id is not null
                   when 'sem_idade' then not b.age_ok
                   when 'sem_mfa' then b.role <> 'leitor' and not b.mfa
                   else true end
         order by b.created_at desc, b.id
         limit greatest(1, least(coalesce(p_limit, 25), 100)) offset greatest(0, coalesce(p_offset, 0));
end;
$$;

-- Ficha de uma conta: sessões (rede mascarada; endereço completo só para admin), banimentos e histórico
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
        'recovery', coalesce((select jsonb_build_object('status', r.status, 'requested_at', r.requested_at, 'available_at', r.available_at)
                  from public.mfa_recoveries r where r.user_id = p_id order by r.requested_at desc limit 1), '{}'::jsonb)
    );
end;
$$;

-- Quem pode moderar quem: admin modera qualquer conta que não seja de administrador; coordenador só
-- leitores. Ninguém modera a si mesmo. Contas de administrador nunca são banidas pelo painel.
create or replace function public.can_moderate(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select p_id is distinct from auth.uid()
       and coalesce((select case public.my_role()
                                when 'admin' then t.role <> 'admin'
                                when 'coordenador' then t.role = 'leitor'
                                else false end
                       from public.profiles t where t.id = p_id), false);
$$;

-- Bane uma conta. p_days: 1 a 3650 dias; null = permanente. Encerra as sessões na hora.
create or replace function public.ban_account(p_id uuid, p_reason text, p_days int default null)
returns bigint
language plpgsql security definer set search_path = public
as $$
declare
    who text := coalesce((select p.name from public.profiles p where p.id = auth.uid()), '');
    target text;
    reason text := left(trim(coalesce(p_reason, '')), 500);
    until timestamptz;
    nid bigint;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if not public.can_moderate(p_id) then
        raise exception 'você não pode banir esta conta' using errcode = '42501';
    end if;
    if char_length(reason) < 3 then
        raise exception 'informe o motivo' using errcode = '22023';
    end if;
    if p_days is not null and (p_days < 1 or p_days > 3650) then
        raise exception 'prazo inválido' using errcode = '22023';
    end if;
    until := case when p_days is null then null else now() + make_interval(days => p_days) end;
    select p.name into target from public.profiles p where p.id = p_id;
    update public.account_bans set revoked_at = now(), revoked_by_name = left(who, 200), revoke_reason = 'Substituído por um banimento novo'
     where user_id = p_id and revoked_at is null;
    insert into public.account_bans (user_id, user_label, reason, created_by, created_by_name, expires_at)
    values (p_id, left(coalesce(target, ''), 200), reason, auth.uid(), left(who, 200), until) returning id into nid;
    -- O Supabase Auth recusa login e renovação; "permanente" = 100 anos
    update auth.users set banned_until = coalesce(until, now() + interval '100 years') where id = p_id;
    delete from auth.sessions where user_id = p_id;
    delete from public.push_subscriptions where user_id = p_id;
    perform public.audit('account.ban', 'profile', p_id::text, coalesce(target, ''),
                         jsonb_build_object('days', p_days, 'reason', left(reason, 200)));
    return nid;
end;
$$;

create or replace function public.unban_account(p_ban bigint, p_reason text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare
    who text := coalesce((select p.name from public.profiles p where p.id = auth.uid()), '');
    b public.account_bans;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    select * into b from public.account_bans where id = p_ban and revoked_at is null;
    if not found then
        raise exception 'banimento não encontrado' using errcode = '22023';
    end if;
    if b.user_id is not null and not public.can_moderate(b.user_id) then
        raise exception 'você não pode alterar esta conta' using errcode = '42501';
    end if;
    update public.account_bans set revoked_at = now(), revoked_by_name = left(who, 200), revoke_reason = left(trim(coalesce(p_reason, '')), 500) where id = p_ban;
    if b.user_id is not null and not exists (select 1 from public.account_bans x where x.user_id = b.user_id and x.revoked_at is null and (x.expires_at is null or x.expires_at > now())) then
        update auth.users set banned_until = null where id = b.user_id;
    end if;
    perform public.audit('account.unban', 'profile', coalesce(b.user_id::text, ''), b.user_label, jsonb_build_object('reason', left(trim(coalesce(p_reason, '')), 200)));
end;
$$;

-- Bloqueio de rede (só admin, 1 a 90 dias). p_user: bloqueia as redes das sessões dessa conta (IPv4 /32,
-- IPv6 /64). p_network: uma rede informada (no máximo /24 no IPv4 e /48 no IPv6). Encerra as sessões
-- dessas redes (menos as de administradores). A auditoria guarda só a rede mascarada.
create or replace function public.block_network(p_reason text, p_days int default 7, p_user uuid default null, p_network text default null)
returns int
language plpgsql security definer set search_path = public
as $$
declare
    who text := coalesce((select p.name from public.profiles p where p.id = auth.uid()), '');
    reason text := left(trim(coalesce(p_reason, '')), 500);
    nets cidr[];
    n cidr;
    added int := 0;
begin
    if not public.is_admin() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if char_length(reason) < 3 then
        raise exception 'informe o motivo' using errcode = '22023';
    end if;
    if p_days is null or p_days < 1 or p_days > 90 then
        raise exception 'prazo inválido (1 a 90 dias)' using errcode = '22023';
    end if;
    if p_user is not null then
        if not public.can_moderate(p_user) then
            raise exception 'você não pode bloquear a rede desta conta' using errcode = '42501';
        end if;
        select coalesce(array_agg(distinct network(set_masklen(s.ip, case when family(s.ip) = 4 then 32 else 64 end))), '{}')
          into nets from auth.sessions s where s.user_id = p_user and s.ip is not null;
    elsif p_network is not null then
        begin
            n := network(trim(p_network)::inet);   -- "1.2.3.4" vira 1.2.3.4/32; "1.2.3.0/24" fica igual
        exception when others then
            raise exception 'rede inválida' using errcode = '22023';
        end;
        if (family(n) = 4 and masklen(n) < 24) or (family(n) = 6 and masklen(n) < 48) then
            raise exception 'rede ampla demais (mínimo /24 no IPv4 e /48 no IPv6)' using errcode = '22023';
        end if;
        nets := array[n];
    end if;
    if nets is null or cardinality(nets) = 0 then
        raise exception 'nenhuma rede para bloquear' using errcode = '22023';
    end if;
    foreach n in array nets loop
        if not exists (select 1 from public.ip_blocks b where b.network = n and b.revoked_at is null and b.expires_at > now()) then
            insert into public.ip_blocks (network, reason, source_user, created_by_name, expires_at)
            values (n, reason, p_user, left(who, 200), now() + make_interval(days => p_days));
            added := added + 1;
        end if;
        delete from auth.sessions s where s.ip <<= n
           and not exists (select 1 from public.profiles p where p.id = s.user_id and p.role = 'admin');
        perform public.audit('site.ip_block', 'network', '', public.mask_ip(host(n)::inet), jsonb_build_object('days', p_days, 'reason', left(reason, 200)));
    end loop;
    return added;
end;
$$;

create or replace function public.unblock_network(p_id bigint, p_reason text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare b public.ip_blocks;
begin
    if not public.is_admin() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    update public.ip_blocks set revoked_at = now(), revoked_by_name = left(coalesce((select p.name from public.profiles p where p.id = auth.uid()), ''), 200),
           revoke_reason = left(trim(coalesce(p_reason, '')), 500)
     where id = p_id and revoked_at is null returning * into b;
    if not found then
        raise exception 'bloqueio não encontrado' using errcode = '22023';
    end if;
    perform public.audit('site.ip_unblock', 'network', '', public.mask_ip(host(b.network)::inet), '{}'::jsonb);
end;
$$;

-- ---------- 5. CAPTCHA conferido no servidor (comentários e denúncias) ----------
create table if not exists public.captcha_passes (
    id         bigint generated always as identity primary key,
    user_id    uuid not null references auth.users (id) on delete cascade,
    action     text not null check (action in ('comment', 'report')),
    created_at timestamptz not null default now(),
    used_at    timestamptz
);
create index if not exists captcha_passes_user_idx on public.captcha_passes (user_id, action, created_at desc);
alter table public.captcha_passes enable row level security;
revoke all on public.captcha_passes from anon, authenticated;

-- Liga a exigência: existe o segredo compartilhado com a Function /api/verify
create or replace function public.captcha_required()
returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from vault.decrypted_secrets v where v.name = 'jb_captcha_hook_secret') $$;

-- Chamada pela Function /api/verify, com o token da conta e o segredo, depois de o Turnstile aprovar.
-- Libera um envio da ação por 5 minutos.
create or replace function public.captcha_grant(p_secret text, p_action text)
returns void
language plpgsql security definer set search_path = public
as $$
declare s text;
begin
    select v.decrypted_secret into s from vault.decrypted_secrets v where v.name = 'jb_captcha_hook_secret';
    if s is null or p_secret is null or p_secret <> s or auth.uid() is null then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_action not in ('comment', 'report') then
        raise exception 'ação inválida' using errcode = '22023';
    end if;
    delete from public.captcha_passes where user_id = auth.uid() and created_at < now() - interval '1 day';
    if (select count(*) from public.captcha_passes where user_id = auth.uid() and created_at > now() - interval '10 minutes') >= 20 then
        raise exception 'muitas verificações seguidas' using errcode = '54000';
    end if;
    insert into public.captcha_passes (user_id, action) values (auth.uid(), p_action);
end;
$$;

-- Antes de gravar um comentário ou denúncia pela API: consome uma liberação (uma por envio)
create or replace function public.captcha_consume()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
    pid bigint;
    act text := case tg_table_name when 'comments' then 'comment' else 'report' end;
begin
    if coalesce(current_setting('role', true), 'none') not in ('anon', 'authenticated') or not public.captcha_required() then
        return new;
    end if;
    select c.id into pid from public.captcha_passes c
     where c.user_id = auth.uid() and c.action = act and c.used_at is null and c.created_at > now() - interval '5 minutes'
     order by c.created_at desc limit 1 for update skip locked;
    if pid is null then
        raise exception 'JB: captcha: confirme a verificação anti-robô antes de enviar' using errcode = '42501';
    end if;
    update public.captcha_passes set used_at = now() where id = pid;
    return new;
end;
$$;
drop trigger if exists captcha_comments on public.comments;
create trigger captcha_comments before insert on public.comments for each row execute function public.captcha_consume();
drop trigger if exists captcha_reports on public.reports;
create trigger captcha_reports before insert on public.reports for each row execute function public.captcha_consume();

-- ---------- 6. Aparência do site ----------
alter table public.site_settings add column if not exists educa_visible boolean not null default true;
alter table public.site_settings add column if not exists decoration text not null default '';
alter table public.site_settings add column if not exists banner_message text not null default '';
alter table public.site_settings add column if not exists decoration_starts timestamptz;
alter table public.site_settings add column if not exists decoration_ends timestamptz;
alter table public.site_settings add column if not exists appearance_changed_at timestamptz;
alter table public.site_settings add column if not exists appearance_changed_by text not null default '';
alter table public.site_settings drop constraint if exists site_settings_decoration_check;
alter table public.site_settings add constraint site_settings_decoration_check
    check (decoration in ('', 'natal', 'ano-novo', 'carnaval', 'pascoa', 'junina', 'independencia'));
alter table public.site_settings drop constraint if exists site_settings_banner_check;
alter table public.site_settings add constraint site_settings_banner_check
    check (char_length(banner_message) <= 200 and banner_message !~ '[<>]');
alter table public.site_settings drop constraint if exists site_settings_schedule_check;
alter table public.site_settings add constraint site_settings_schedule_check
    check (decoration_starts is null or decoration_ends is null or decoration_ends > decoration_starts);

-- Estado público: lockdown (migração 10) + JB Educa visível + decoração/mensagem só dentro da agenda
create or replace function public.site_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
    select jsonb_build_object('lockdown', s.lockdown, 'message', case when s.lockdown then s.lockdown_message else '' end,
                              'since', case when s.lockdown then s.changed_at end,
                              'educa', s.educa_visible,
                              'decoration', case when on_air then s.decoration else '' end,
                              'banner', case when on_air then s.banner_message else '' end)
      from public.site_settings s,
           lateral (select (s.decoration_starts is null or s.decoration_starts <= now())
                       and (s.decoration_ends is null or s.decoration_ends > now()) as on_air) w
     where s.id = 1;
$$;

-- Configuração completa (painel, coordenação lê; só admin muda)
create or replace function public.site_appearance()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return (select jsonb_build_object('educa', s.educa_visible, 'decoration', s.decoration, 'banner', s.banner_message,
                                      'starts', s.decoration_starts, 'ends', s.decoration_ends,
                                      'changed_at', s.appearance_changed_at, 'changed_by', s.appearance_changed_by)
              from public.site_settings s where s.id = 1);
end;
$$;

create or replace function public.set_site_appearance(p_educa boolean, p_decoration text, p_banner text, p_starts timestamptz default null, p_ends timestamptz default null)
returns void
language plpgsql security definer set search_path = public
as $$
declare
    banner text := left(regexp_replace(trim(coalesce(p_banner, '')), '[[:cntrl:]]+', ' ', 'g'), 200);
    deco text := coalesce(p_decoration, '');
begin
    if not public.is_admin() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if deco not in ('', 'natal', 'ano-novo', 'carnaval', 'pascoa', 'junina', 'independencia') then
        raise exception 'decoração inválida' using errcode = '22023';
    end if;
    if banner ~ '[<>]' then
        raise exception 'a mensagem não pode ter HTML' using errcode = '22023';
    end if;
    if p_starts is not null and p_ends is not null and p_ends <= p_starts then
        raise exception 'o fim precisa ser depois do início' using errcode = '22023';
    end if;
    update public.site_settings
       set educa_visible = coalesce(p_educa, true), decoration = deco, banner_message = banner,
           decoration_starts = p_starts, decoration_ends = p_ends, appearance_changed_at = now(),
           appearance_changed_by = coalesce((select p.name from public.profiles p where p.id = auth.uid()), '')
     where id = 1;
    perform public.audit('site.appearance', 'site', '1', 'Aparência do site',
                         jsonb_build_object('educa', coalesce(p_educa, true), 'decoration', deco, 'banner', left(banner, 120), 'starts', p_starts, 'ends', p_ends));
end;
$$;

-- ---------- 7. Integrações RSS ----------
create table if not exists public.rss_sources (
    id               uuid primary key default gen_random_uuid(),
    url              text not null unique check (char_length(url) <= 500 and url ~ '^https://[^[:space:]"''<>\\]{4,}$'),
    title            text not null default '' check (char_length(title) <= 200),
    site_url         text not null default '' check (site_url = '' or char_length(site_url) <= 500 and site_url ~ '^https?://[^[:space:]"''<>\\]{4,}$'),
    status           text not null default 'pendente' check (status in ('pendente', 'aprovada', 'revogada')),
    active           boolean not null default false,
    created_at       timestamptz not null default now(),
    created_by_name  text not null default '' check (char_length(created_by_name) <= 200),
    approved_at      timestamptz,
    approved_by_name text not null default '' check (char_length(approved_by_name) <= 200),
    last_sync_at     timestamptz,
    last_error       text not null default '' check (char_length(last_error) <= 300),
    item_count       int not null default 0,
    constraint rss_active_only_approved check (not active or status = 'aprovada')
);
alter table public.rss_sources enable row level security;
revoke all on public.rss_sources from anon, authenticated;
-- O público lê só nome e site das fontes aprovadas e ativas (para dar o crédito); o resto, pelo painel (RPC)
grant select (id, title, site_url, status, active) on public.rss_sources to anon, authenticated;
drop policy if exists "rss_sources: ler aprovadas" on public.rss_sources;
create policy "rss_sources: ler aprovadas" on public.rss_sources for select to anon, authenticated
    using (status = 'aprovada' and active and (not (select public.site_locked()) or (select public.is_staff())));

create table if not exists public.rss_items (
    id           bigint generated always as identity primary key,
    source_id    uuid not null references public.rss_sources (id) on delete cascade,
    guid         text not null check (char_length(guid) between 1 and 500),
    title        text not null check (char_length(title) between 1 and 300),
    link         text not null check (char_length(link) <= 1000 and link ~ '^https?://[^[:space:]"''<>\\]{4,}$'),
    summary      text not null default '' check (char_length(summary) <= 600),
    author       text not null default '' check (char_length(author) <= 150),
    published_at timestamptz,
    fetched_at   timestamptz not null default now(),
    unique (source_id, guid)
);
create index if not exists rss_items_recent_idx on public.rss_items (published_at desc nulls last, id desc);
alter table public.rss_items enable row level security;
revoke all on public.rss_items from anon, authenticated;
grant select on public.rss_items to anon, authenticated;
drop policy if exists "rss_items: ler de fontes aprovadas" on public.rss_items;
create policy "rss_items: ler de fontes aprovadas" on public.rss_items for select to anon, authenticated
    using (exists (select 1 from public.rss_sources s where s.id = source_id and s.status = 'aprovada' and s.active)
           and (not (select public.site_locked()) or (select public.is_staff())));

-- Painel: todas as fontes com o estado completo (coordenação)
create or replace function public.rss_sources_admin()
returns setof public.rss_sources
language plpgsql stable security definer set search_path = public
as $$
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query select * from public.rss_sources order by created_at desc;
end;
$$;

-- Cadastrar (coordenação): entra como pendente, inativa, sem importar nada
create or replace function public.rss_add_source(p_url text, p_title text default '', p_site text default '')
returns uuid
language plpgsql security definer set search_path = public
as $$
declare nid uuid; u text := trim(coalesce(p_url, ''));
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if char_length(u) > 500 or u !~ '^https://[^[:space:]"''<>\\]{4,}$' then
        raise exception 'endereço inválido (use https://)' using errcode = '22023';
    end if;
    if (select count(*) from public.rss_sources) >= 50 then
        raise exception 'limite de 50 fontes' using errcode = '54000';
    end if;
    insert into public.rss_sources (url, title, site_url, created_by_name)
    values (u, left(trim(coalesce(p_title, '')), 200),
            case when char_length(trim(coalesce(p_site, ''))) <= 500 and trim(coalesce(p_site, '')) ~ '^https?://[^[:space:]"''<>\\]{4,}$' then trim(p_site) else '' end,
            left(coalesce((select p.name from public.profiles p where p.id = auth.uid()), ''), 200))
    returning id into nid;
    perform public.audit('rss.create', 'rss', nid::text, u, '{}'::jsonb);
    return nid;
end;
$$;

-- Aprovar ou revogar (só administrador). Revogar desativa a fonte e apaga os itens importados.
create or replace function public.rss_review(p_id uuid, p_approve boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare who text := left(coalesce((select p.name from public.profiles p where p.id = auth.uid()), ''), 200); u text;
begin
    if not public.is_admin() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_approve then
        update public.rss_sources set status = 'aprovada', approved_at = now(), approved_by_name = who where id = p_id returning url into u;
    else
        update public.rss_sources set status = 'revogada', active = false where id = p_id returning url into u;
        delete from public.rss_items where source_id = p_id;
        update public.rss_sources set item_count = 0 where id = p_id;
    end if;
    if u is null then
        raise exception 'fonte não encontrada' using errcode = '22023';
    end if;
    perform public.audit(case when p_approve then 'rss.approve' else 'rss.revoke' end, 'rss', p_id::text, u, '{}'::jsonb);
end;
$$;

-- Ativar/desativar (coordenação), só fontes aprovadas
create or replace function public.rss_toggle(p_id uuid, p_active boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare u text;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    update public.rss_sources set active = coalesce(p_active, false) where id = p_id and (status = 'aprovada' or not coalesce(p_active, false)) returning url into u;
    if u is null then
        raise exception 'só fontes aprovadas podem ser ativadas' using errcode = '22023';
    end if;
    perform public.audit(case when p_active then 'rss.on' else 'rss.off' end, 'rss', p_id::text, u, '{}'::jsonb);
end;
$$;

create or replace function public.rss_remove(p_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare u text;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    -- Coordenador remove pendentes e revogadas; uma fonte aprovada só o administrador remove
    delete from public.rss_sources where id = p_id and (status <> 'aprovada' or public.is_admin()) returning url into u;
    if u is null then
        raise exception 'fonte não encontrada ou aprovada (só o administrador remove)' using errcode = '42501';
    end if;
    perform public.audit('rss.delete', 'rss', p_id::text, u, '{}'::jsonb);
end;
$$;

-- Grava o resultado de uma sincronização (lido pela Function /api/rss). Só fontes aprovadas e ativas.
-- Cada item é conferido de novo aqui: texto puro, links http(s), tamanhos. Guarda os 100 mais recentes.
create or replace function public.rss_store(p_id uuid, p_items jsonb, p_title text default '', p_error text default '')
returns int
language plpgsql security definer set search_path = public
as $$
declare it jsonb; n int := 0; pub timestamptz; t text; l text;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if not exists (select 1 from public.rss_sources s where s.id = p_id and s.status = 'aprovada' and s.active) then
        raise exception 'fonte não aprovada ou inativa' using errcode = '42501';
    end if;
    if coalesce(p_error, '') <> '' then
        update public.rss_sources set last_sync_at = now(), last_error = left(p_error, 300) where id = p_id;
        return 0;
    end if;
    for it in select * from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]'::jsonb end) limit 50 loop
        t := left(trim(regexp_replace(coalesce(it ->> 'title', ''), '[[:cntrl:]]+', ' ', 'g')), 300);
        l := trim(coalesce(it ->> 'link', ''));
        continue when t = '' or char_length(l) > 1000 or l !~ '^https?://[^[:space:]"''<>\\]{4,}$';
        begin
            pub := (it ->> 'published')::timestamptz;
        exception when others then
            pub := null;
        end;
        if pub > now() + interval '1 day' then pub := null; end if;
        insert into public.rss_items (source_id, guid, title, link, summary, author, published_at)
        values (p_id, left(coalesce(nullif(trim(it ->> 'guid'), ''), l), 500), t, l,
                left(trim(regexp_replace(coalesce(it ->> 'summary', ''), '[[:cntrl:]]+', ' ', 'g')), 600),
                left(trim(coalesce(it ->> 'author', '')), 150), pub)
        on conflict (source_id, guid) do update set title = excluded.title, link = excluded.link, summary = excluded.summary,
                author = excluded.author, published_at = excluded.published_at;
        n := n + 1;
    end loop;
    delete from public.rss_items where id in (select i.id from public.rss_items i where i.source_id = p_id
                                                order by i.published_at desc nulls last, i.id desc offset 100);
    update public.rss_sources
       set last_sync_at = now(), last_error = '', item_count = (select count(*) from public.rss_items i where i.source_id = p_id),
           title = case when title = '' then left(trim(coalesce(p_title, '')), 200) else title end
     where id = p_id;
    return n;
end;
$$;

-- ---------- 8. Aba Segurança: push, CAPTCHA e moderação ----------
create or replace function public.security_overview()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare hook text := (select v.decrypted_secret from vault.decrypted_secrets v where v.name = 'jb_push_hook_url');
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'accounts', (select count(*) from public.profiles),
        'age_pending', (select count(*) from public.profiles where age_verified_at is null),
        'with_mfa', (select count(distinct user_id) from auth.mfa_factors where status = 'verified'),
        'staff', coalesce((select jsonb_agg(jsonb_build_object(
                'id', p.id, 'name', p.name, 'role', p.role,
                'mfa', exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status = 'verified'),
                'age_ok', p.age_verified_at is not null,
                'last_sign_in', u.last_sign_in_at)
                order by case p.role when 'admin' then 0 when 'coordenador' then 1 when 'jornalista' then 2 else 3 end, p.name)
            from public.profiles p join auth.users u on u.id = p.id
            where p.role in ('admin', 'coordenador', 'jornalista', 'professor')), '[]'::jsonb),
        'audit_24h', (select count(*) from public.audit_log where at > now() - interval '24 hours'),
        'push_devices', (select count(*) from public.push_subscriptions),
        'push_ready', exists (select 1 from vault.decrypted_secrets v where v.name = 'jb_push_hook_secret')
                      and to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is not null,
        -- endereço do Vault com cara de exemplo (SEU-SITE) ou fora do formato https://…/api/push
        'push_hook_ok', hook is not null and hook ~ '^https://[a-z0-9.-]+(:[0-9]+)?/api/push$' and hook !~* 'seu-site',
        'captcha_server', public.captcha_required(),
        'bans_active', (select count(*) from public.account_bans where revoked_at is null and (expires_at is null or expires_at > now())),
        'ip_blocks_active', (select count(*) from public.ip_blocks where revoked_at is null and expires_at > now()),
        'mfa_recoveries_pending', (select count(*) from public.mfa_recoveries where status = 'pendente'));
end;
$$;

-- ---------- Privilégios das funções ----------
revoke all on function public.session_alive() from public, anon;
revoke all on function public.session_network_blocked() from public, anon;
revoke all on function public.session_trusted() from public, anon;
revoke all on function public.mask_ip(inet) from public, anon, authenticated;
revoke all on function public.email_proof_recent() from public, anon;
revoke all on function public.can_moderate(uuid) from public, anon;
revoke all on function public.captcha_required() from public, anon;
revoke all on function public.captcha_consume() from public, anon, authenticated;
revoke all on function public.my_sessions() from public, anon;
revoke all on function public.end_session(uuid) from public, anon;
revoke all on function public.end_other_sessions() from public, anon;
revoke all on function public.mfa_recovery_status() from public, anon;
revoke all on function public.mfa_recovery_request() from public, anon;
revoke all on function public.mfa_recovery_cancel() from public, anon;
revoke all on function public.mfa_recovery_complete() from public, anon;
revoke all on function public.admin_users(text, text, int, int) from public, anon;
revoke all on function public.admin_user_detail(uuid) from public, anon;
revoke all on function public.ban_account(uuid, text, int) from public, anon;
revoke all on function public.unban_account(bigint, text) from public, anon;
revoke all on function public.block_network(text, int, uuid, text) from public, anon;
revoke all on function public.unblock_network(bigint, text) from public, anon;
revoke all on function public.captcha_grant(text, text) from public, anon;
revoke all on function public.site_appearance() from public, anon;
revoke all on function public.set_site_appearance(boolean, text, text, timestamptz, timestamptz) from public, anon;
revoke all on function public.rss_sources_admin() from public, anon;
revoke all on function public.rss_add_source(text, text, text) from public, anon;
revoke all on function public.rss_review(uuid, boolean) from public, anon;
revoke all on function public.rss_toggle(uuid, boolean) from public, anon;
revoke all on function public.rss_remove(uuid) from public, anon;
revoke all on function public.rss_store(uuid, jsonb, text, text) from public, anon;
grant execute on function public.session_alive(), public.session_network_blocked(), public.session_trusted(), public.email_proof_recent(),
    public.can_moderate(uuid), public.captcha_required(),
    public.my_sessions(), public.end_session(uuid), public.end_other_sessions(),
    public.mfa_recovery_status(), public.mfa_recovery_request(), public.mfa_recovery_cancel(), public.mfa_recovery_complete(),
    public.admin_users(text, text, int, int), public.admin_user_detail(uuid), public.ban_account(uuid, text, int), public.unban_account(bigint, text),
    public.block_network(text, int, uuid, text), public.unblock_network(bigint, text), public.captcha_grant(text, text),
    public.site_appearance(), public.set_site_appearance(boolean, text, text, timestamptz, timestamptz),
    public.rss_sources_admin(), public.rss_add_source(text, text, text), public.rss_review(uuid, boolean), public.rss_toggle(uuid, boolean),
    public.rss_remove(uuid), public.rss_store(uuid, jsonb, text, text) to authenticated;
-- my_role/is_* continuam com os privilégios das migrações anteriores (create or replace mantém)

-- ---------- CAPTCHA no servidor: segredo no Vault (uma vez, no SQL Editor; NÃO deixe o valor em arquivo) ----------
-- select vault.create_secret('<o mesmo valor de CAPTCHA_HOOK_SECRET no Cloudflare>', 'jb_captcha_hook_secret');
-- Enquanto este segredo não existir, comentários e denúncias não exigem o CAPTCHA no servidor.
