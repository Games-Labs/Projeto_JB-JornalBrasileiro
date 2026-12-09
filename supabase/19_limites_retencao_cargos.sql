-- =====================================================================
-- JB — Migração 19: limites por conta e por rede, retenção da auditoria, segredos do Vault,
-- CAPTCHA da newsletter, ajustes de cargos, colunas internas das matérias e imagens órfãs
-- Idempotente. Rode depois da 18, JUNTO com a publicação do site novo:
--   * a newsletter passa a exigir o CAPTCHA (quando o CAPTCHA do servidor está ligado), e o
--     site antigo grava a inscrição direto na tabela;
--   * news.created_by e news.editors deixam de ser legíveis pela API (o site novo não pede
--     essas colunas; o antigo pede e deixaria de carregar as matérias);
--   * reports.attachment (legado) é removida (o site antigo ainda a envia).
-- O que muda:
--  1. rate_hits + rate_take()/client_key(): limites por conta ou por rede (IP em hash, guardado
--     no máximo 1 dia; nada de IP em claro).
--  2. hit_news/hit_site: no máximo 1 leitura por matéria a cada 10 min e 300 leituras / 120
--     páginas a cada 10 min por rede; visitante novo conta no máximo 10 vezes por dia por rede.
--     Acima disso a chamada é ignorada sem erro.
--  3. throttle_inserts: além do limite global (150/10 min), 5 denúncias por hora por conta e
--     5 inscrições na newsletter por hora por conta (ou por rede, sem conta).
--  4. audit_log: apaga registros com mais de 365 dias (e account.mfa.code_failed com mais de
--     90 dias), de vez em quando, a cada inserção.
--  5. Segredos do Vault com menos de 32 caracteres contam como ausentes (vault_secret()).
--     site_settings.captcha_enforced: CAPTCHA obrigatório mesmo sem o segredo (falha fechado).
--     hook_secret_matches(): as Functions conferem se o segredo delas é igual ao do Vault.
--  6. Newsletter com CAPTCHA conferido no servidor: newsletter_add() (só a Function /api/verify
--     sabe o segredo) e gatilho newsletter_captcha.
--  7. Cargos: a coordenação não vê as sessões nem o navegador dos administradores; o último
--     administrador não pode ser rebaixado nem apagado; um lockdown ligado por administrador
--     só é desligado por administrador.
--  8. news.created_by e news.editors fora do select de anon/authenticated; a equipe lê pela
--     função news_staff_meta().
--  9. reports.attachment (legado, só metadados) removida.
-- 10. storage_orphans(): imagens e anexos sem referência há mais de 1 dia (o painel apaga
--     pela API do Storage).
-- =====================================================================

-- ---------- 1. Limites por conta / rede ----------
create table if not exists public.rate_hits (
    bucket text not null,
    key    text not null,
    at     timestamptz not null default now()
);
create index if not exists rate_hits_lookup_idx on public.rate_hits (bucket, key, at desc);
create index if not exists rate_hits_at_idx on public.rate_hits (at);
alter table public.rate_hits enable row level security;
revoke all on public.rate_hits from public, anon, authenticated;

-- Rede de quem chama: o primeiro endereço de X-Forwarded-For (o gateway do Supabase o define),
-- em hash. A Function /api/verify informa a rede do leitor por jb.client (só dentro das funções
-- protegidas pelo segredo). Sem cabeçalho (SQL Editor) = 'local'.
create or replace function public.client_key()
returns text
language plpgsql stable security definer set search_path = public
as $$
declare
    k text := nullif(current_setting('jb.client', true), '');
    h json;
    ip text;
begin
    if k is not null then return k; end if;
    begin
        h := nullif(current_setting('request.headers', true), '')::json;
    exception when others then h := null;
    end;
    ip := trim(split_part(coalesce(h ->> 'x-forwarded-for', h ->> 'cf-connecting-ip', ''), ',', 1));
    if ip = '' then return 'local'; end if;
    return md5('jb-rede:' || ip);
end;
$$;

-- true = cabe no limite (e registra); false = passou do limite (nada registrado)
create or replace function public.rate_take(p_bucket text, p_key text, p_max int, p_window interval)
returns boolean
language plpgsql security definer set search_path = public
as $$
begin
    if random() < 0.02 then
        delete from public.rate_hits where at < now() - interval '1 day';
    end if;
    if (select count(*) from public.rate_hits h
         where h.bucket = p_bucket and h.key = coalesce(p_key, '') and h.at > now() - p_window) >= p_max then
        return false;
    end if;
    insert into public.rate_hits (bucket, key) values (left(p_bucket, 80), left(coalesce(p_key, ''), 80));
    return true;
end;
$$;
revoke all on function public.client_key() from public, anon, authenticated;
revoke all on function public.rate_take(text, text, int, interval) from public, anon, authenticated;

-- ---------- 2. Contadores de leitura e de visitas ----------
create or replace function public.hit_news(p_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare k text := public.client_key();
begin
    if public.site_locked() or not exists (select 1 from public.news where id = p_id and status = 'publicada' and date <= now()) then
        return;
    end if;
    if not public.rate_take('hit:news:' || p_id::text, k, 1, interval '10 minutes')
       or not public.rate_take('hit:news', k, 300, interval '10 minutes') then
        return;   -- acima do limite: ignora sem erro (o leitor não percebe)
    end if;
    insert into public.news_views (news_id, count) values (p_id, 1)
    on conflict (news_id) do update set count = public.news_views.count + 1;
end;
$$;

create or replace function public.hit_site(p_new boolean default false)
returns void
language plpgsql security definer set search_path = public
as $$
declare
    k text := public.client_key();
    fresh boolean := coalesce(p_new, false);
begin
    if public.site_locked() or not public.rate_take('hit:site', k, 120, interval '10 minutes') then
        return;
    end if;
    if fresh and not public.rate_take('hit:site:new', k, 10, interval '1 day') then
        fresh := false;
    end if;
    insert into public.site_visits (day, views, visitors)
    values ((now() at time zone 'America/Sao_Paulo')::date, 1, case when fresh then 1 else 0 end)
    on conflict (day) do update set views = public.site_visits.views + 1, visitors = public.site_visits.visitors + excluded.visitors;
end;
$$;
revoke all on function public.hit_news(uuid) from public;
revoke all on function public.hit_site(boolean) from public;
grant execute on function public.hit_news(uuid), public.hit_site(boolean) to anon, authenticated;

-- ---------- 3. Limites por conta em denúncias e newsletter ----------
create or replace function public.throttle_inserts()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
    -- papel da requisição (PostgREST faz SET ROLE); current_user aqui seria o dono da função
    if coalesce(current_setting('role', true), 'none') not in ('anon', 'authenticated') then return new; end if;
    if tg_table_name = 'comments' then
        if new.user_id is not null then
            select count(*) into n from public.comments where user_id = new.user_id and date > now() - interval '1 minute';
            if n >= 5 then raise exception 'JB: muitos comentários seguidos; aguarde um minuto' using errcode = '54000'; end if;
        else
            select count(*) into n from public.comments where user_id is null and date > now() - interval '10 minutes';
            if n >= 150 then raise exception 'JB: muitos comentários de visitantes; tente mais tarde' using errcode = '54000'; end if;
        end if;
    elsif tg_table_name = 'reports' then
        select count(*) into n from public.reports where date > now() - interval '10 minutes';
        if n >= 150 then raise exception 'JB: muitas denúncias em pouco tempo; tente mais tarde' using errcode = '54000'; end if;
        -- por conta (a denúncia não guarda a conta: o registro fica só em rate_hits, por 1 dia no máximo)
        if not public.rate_take('report', coalesce(auth.uid()::text, public.client_key()), 5, interval '1 hour') then
            raise exception 'JB: muitas denúncias seguidas desta conta; tente de novo em uma hora' using errcode = '54000';
        end if;
    elsif tg_table_name = 'newsletter' then
        select count(*) into n from public.newsletter where created_at > now() - interval '10 minutes';
        if n >= 150 then raise exception 'JB: muitas inscrições em pouco tempo; tente mais tarde' using errcode = '54000'; end if;
        if not public.rate_take('newsletter', coalesce(auth.uid()::text, public.client_key()), 5, interval '1 hour') then
            raise exception 'JB: muitas inscrições seguidas; tente de novo em uma hora' using errcode = '54000';
        end if;
    end if;
    return new;
end;
$$;
revoke all on function public.throttle_inserts() from public, anon, authenticated;

-- ---------- 4. Retenção da auditoria ----------
create or replace function public.audit_prune()
returns void
language plpgsql security definer set search_path = public
as $$
begin
    delete from public.audit_log where at < now() - interval '365 days';
    delete from public.audit_log where action = 'account.mfa.code_failed' and at < now() - interval '90 days';
end;
$$;
create or replace function public.audit_prune_sometimes()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if random() < 0.01 then perform public.audit_prune(); end if;
    return null;
end;
$$;
drop trigger if exists audit_log_prune on public.audit_log;
create trigger audit_log_prune after insert on public.audit_log
    for each statement execute function public.audit_prune_sometimes();
revoke all on function public.audit_prune() from public, anon, authenticated;
revoke all on function public.audit_prune_sometimes() from public, anon, authenticated;

-- ---------- 5. Segredos do Vault e CAPTCHA obrigatório ----------
-- Segredo com menos de 32 caracteres (vazio, "teste"...) conta como ausente.
create or replace function public.vault_secret(p_name text)
returns text
language sql stable security definer set search_path = public
as $$
    select v.decrypted_secret from vault.decrypted_secrets v
     where v.name = p_name and char_length(coalesce(v.decrypted_secret, '')) >= 32
     limit 1
$$;
revoke all on function public.vault_secret(text) from public, anon, authenticated;

alter table public.site_settings add column if not exists captcha_enforced boolean not null default false;
alter table public.site_settings add column if not exists lockdown_by_admin boolean not null default false;

-- CAPTCHA exigido: com o segredo válido no Vault OU com captcha_enforced ligado (nesse caso,
-- sem o segredo nenhum comentário, denúncia ou inscrição passa: falha fechado).
-- Ligar: update public.site_settings set captcha_enforced = true where id = 1;
create or replace function public.captcha_required()
returns boolean
language sql stable security definer set search_path = public
as $$
    select coalesce((select s.captcha_enforced from public.site_settings s where s.id = 1), false)
        or public.vault_secret('jb_captcha_hook_secret') is not null
$$;

create or replace function public.captcha_grant(p_secret text, p_action text)
returns void
language plpgsql security definer set search_path = public
as $$
declare s text := public.vault_secret('jb_captcha_hook_secret');
begin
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

create or replace function public.push_gone(p_secret text, p_endpoints text[])
returns int
language plpgsql security definer set search_path = public
as $$
declare
    s text := public.vault_secret('jb_push_hook_secret');
    n int;
begin
    if s is null or p_secret is null or p_secret <> s then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    delete from public.push_subscriptions where endpoint = any (coalesce(p_endpoints, '{}'));
    get diagnostics n = row_count;
    return n;
end;
$$;

create or replace function public.push_dispatch(p_users uuid[], p_title text, p_body text, p_url text, p_tag text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
    hook   text;
    secret text;
    subs   jsonb;
begin
    if p_users is null or cardinality(p_users) = 0 or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
        return;
    end if;
    select v.decrypted_secret into hook from vault.decrypted_secrets v where v.name = 'jb_push_hook_url';
    secret := public.vault_secret('jb_push_hook_secret');
    if hook is null or secret is null or hook !~ '^https://' then
        return;
    end if;
    for subs in
        select jsonb_agg(jsonb_build_object('endpoint', z.endpoint, 'p256dh', z.p256dh, 'auth', z.auth))
          from (select ps.*, (row_number() over (order by ps.endpoint) - 1) / 40 as grp   -- 40 por chamada (limite da Function)
                  from public.push_subscriptions ps where ps.user_id = any (p_users)) z
         group by z.grp
    loop
        perform net.http_post(
            url := hook,
            body := jsonb_build_object('subs', subs, 'title', left(coalesce(p_title, ''), 200), 'body', left(coalesce(p_body, ''), 300),
                                       'url', coalesce(p_url, ''), 'tag', left(coalesce(p_tag, ''), 80)),
            params := '{}'::jsonb,
            headers := jsonb_build_object('Content-Type', 'application/json', 'X-JB-Hook', secret),
            timeout_milliseconds := 8000);
    end loop;
exception when others then
    raise warning 'JB push_dispatch: %', sqlerrm;   -- o aviso no sino do site continua valendo
end;
$$;
revoke all on function public.push_dispatch(uuid[], text, text, text, text) from public, anon, authenticated;

-- As Functions conferem se o segredo DELAS é igual ao do Vault (o painel mostra a diferença).
-- Devolve null sem segredo válido no Vault. Limite: 30 consultas por rede a cada 10 min.
create or replace function public.hook_secret_matches(p_kind text, p_secret text)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare s text;
begin
    if p_kind not in ('captcha', 'push') then
        raise exception 'tipo inválido' using errcode = '22023';
    end if;
    if not public.rate_take('hook-check', public.client_key(), 30, interval '10 minutes') then
        raise exception 'muitas consultas' using errcode = '54000';
    end if;
    s := public.vault_secret(case p_kind when 'captcha' then 'jb_captcha_hook_secret' else 'jb_push_hook_secret' end);
    if s is null then return null; end if;
    return p_secret is not null and p_secret = s;
end;
$$;
revoke all on function public.hook_secret_matches(text, text) from public;
grant execute on function public.hook_secret_matches(text, text) to anon, authenticated;

-- ---------- 6. Newsletter com CAPTCHA no servidor ----------
-- A Function /api/verify confere o Turnstile e chama esta função com o segredo do CAPTCHA e a
-- rede do leitor (em hash). Com o CAPTCHA exigido, inserir direto na tabela é recusado.
create or replace function public.newsletter_add(p_secret text, p_email text, p_client text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare s text := public.vault_secret('jb_captcha_hook_secret');
begin
    if s is null or p_secret is null or p_secret <> s then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    perform set_config('jb.client', left(coalesce(nullif(p_client, ''), public.client_key()), 80), true);
    perform set_config('jb.newsletter_ok', '1', true);
    insert into public.newsletter (email) values (lower(trim(coalesce(p_email, ''))))
    on conflict (email) do nothing;   -- a resposta não revela quem já assina
    perform set_config('jb.newsletter_ok', '', true);
end;
$$;
revoke all on function public.newsletter_add(text, text, text) from public;
grant execute on function public.newsletter_add(text, text, text) to anon, authenticated;

create or replace function public.newsletter_captcha()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if coalesce(current_setting('role', true), 'none') in ('anon', 'authenticated')
       and coalesce(current_setting('jb.newsletter_ok', true), '') <> '1'
       and public.captcha_required() then
        raise exception 'JB: captcha: confirme a verificação anti-robô antes de se inscrever' using errcode = '42501';
    end if;
    return new;
end;
$$;
revoke all on function public.newsletter_captcha() from public, anon, authenticated;
drop trigger if exists newsletter_captcha on public.newsletter;
create trigger newsletter_captcha before insert on public.newsletter
    for each row execute function public.newsletter_captcha();

-- ---------- 7. Cargos ----------
-- 7a. Sessões e navegador dos administradores só para administradores
create or replace function public.admin_user_detail(p_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
    adm boolean := public.is_admin();
    hide boolean := not adm and exists (select 1 from public.profiles p where p.id = p_id and p.role = 'admin');
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'sessions_hidden', hide,
        'sessions', case when hide then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'created_at', s.created_at,
                    'last_seen', greatest(s.created_at, s.updated_at, s.refreshed_at at time zone 'UTC'),
                    'user_agent', left(coalesce(s.user_agent, ''), 300), 'aal', s.aal::text,
                    'network', case when adm then coalesce(host(s.ip), '') else public.mask_ip(s.ip) end) order by s.created_at desc)
                  from auth.sessions s where s.user_id = p_id and (s.not_after is null or s.not_after > now())), '[]'::jsonb) end,
        'bans', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'reason', b.reason, 'created_at', b.created_at, 'by', b.created_by_name,
                    'expires_at', b.expires_at, 'revoked_at', b.revoked_at, 'revoked_by', b.revoked_by_name, 'revoke_reason', b.revoke_reason) order by b.created_at desc)
                  from public.account_bans b where b.user_id = p_id), '[]'::jsonb),
        'history', coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'action', a.action, 'actor', a.actor_name, 'label', a.target_label,
                    'details', case when hide then a.details - 'user_agent' - 'network' - 'ip' else a.details end) order by a.at desc)
                  from (select * from public.audit_log a where a.target_id = p_id::text or a.actor_id = p_id order by a.at desc limit 40) a), '[]'::jsonb),
        'recovery', coalesce((select jsonb_build_object('id', r.id, 'status', r.status, 'requested_at', r.requested_at, 'available_at', r.available_at,
                                                        'needs_approval', r.needs_approval, 'approved_at', r.approved_at, 'approved_by', r.approved_by_name)
                  from public.mfa_recoveries r where r.user_id = p_id order by r.requested_at desc limit 1), '{}'::jsonb),
        'mfa_codes', public.mfa_codes_left(p_id)
    );
end;
$$;

-- 7b. O último administrador não pode ser rebaixado nem apagado (nem pelo SQL Editor:
-- promova outro administrador antes).
create or replace function public.keep_last_admin()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if old.role = 'admin' and (tg_op = 'DELETE' or new.role is distinct from 'admin')
       and not exists (select 1 from public.profiles p where p.role = 'admin' and p.id <> old.id) then
        raise exception 'JB: este é o último administrador; promova outro administrador antes' using errcode = '42501';
    end if;
    return case when tg_op = 'DELETE' then old else new end;
end;
$$;
revoke all on function public.keep_last_admin() from public, anon, authenticated;
drop trigger if exists profiles_keep_last_admin on public.profiles;
create trigger profiles_keep_last_admin before update of role or delete on public.profiles
    for each row execute function public.keep_last_admin();

-- 7c. Lockdown ligado por administrador: só administrador desliga
create or replace function public.set_lockdown(p_on boolean, p_message text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare
    msg text := left(coalesce(trim(p_message), ''), 500);
    who text := coalesce((select p.name from public.profiles p where p.id = auth.uid()), '');
    adm boolean := public.is_admin();
    cur public.site_settings;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    select * into cur from public.site_settings where id = 1 for update;
    if not coalesce(p_on, false) and cur.lockdown and cur.lockdown_by_admin and not adm then
        raise exception 'JB: este bloqueio foi ligado por um administrador; só um administrador pode desligá-lo' using errcode = '42501';
    end if;
    update public.site_settings
       set lockdown = coalesce(p_on, false), lockdown_message = msg, changed_at = now(), changed_by_name = who,
           lockdown_by_admin = coalesce(p_on, false) and adm
     where id = 1;
    perform public.audit(case when coalesce(p_on, false) then 'site.lockdown_on' else 'site.lockdown_off' end,
                         'site', '1', 'Modo lockdown', jsonb_build_object('message', left(msg, 200)));
    perform public.notify_admins(case when coalesce(p_on, false) then 'Modo lockdown LIGADO' else 'Modo lockdown desligado' end,
                                 'Por ' || left(who, 80) || case when coalesce(p_on, false) and msg <> '' then ': ' || left(msg, 200) else '.' end,
                                 'pages/admin-seguranca.html');
end;
$$;
revoke all on function public.set_lockdown(boolean, text) from public, anon;
grant execute on function public.set_lockdown(boolean, text) to authenticated;

-- Painel: estado dos segredos e do CAPTCHA obrigatório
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
        'push_ready', public.vault_secret('jb_push_hook_secret') is not null
                      and to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is not null,
        -- endereço do Vault com cara de exemplo (SEU-SITE) ou fora do formato https://…/api/push
        'push_hook_ok', hook is not null and hook ~ '^https://[a-z0-9.-]+(:[0-9]+)?/api/push$' and hook !~* 'seu-site',
        'captcha_server', public.captcha_required(),
        'captcha_enforced', coalesce((select s.captcha_enforced from public.site_settings s where s.id = 1), false),
        'captcha_secret_ok', public.vault_secret('jb_captcha_hook_secret') is not null,
        'secrets_short', (select coalesce(jsonb_agg(v.name order by v.name), '[]'::jsonb) from vault.decrypted_secrets v
                           where v.name in ('jb_captcha_hook_secret', 'jb_push_hook_secret') and char_length(coalesce(v.decrypted_secret, '')) < 32),
        'lockdown_by_admin', coalesce((select s.lockdown and s.lockdown_by_admin from public.site_settings s where s.id = 1), false),
        'bans_active', (select count(*) from public.account_bans where revoked_at is null and (expires_at is null or expires_at > now())),
        'ip_blocks_active', (select count(*) from public.ip_blocks where revoked_at is null and expires_at > now()),
        'mfa_recoveries_pending', (select count(*) from public.mfa_recoveries where status = 'pendente'));
end;
$$;

-- ---------- 8. Colunas internas das matérias ----------
-- created_by e editors são UUIDs de contas da equipe: saem do select da API. As políticas RLS
-- continuam usando as colunas (o privilégio de coluna não vale para as expressões das políticas).
revoke select on public.news from anon, authenticated;
grant select (id, category, title, subtitle, image, author, body, status, featured, date, kind, verdict, live, sources,
              corrections, updates, timeline, people, chart, updated_at, video, coauthors, division, edit_credits, tags, badges)
    on public.news to anon, authenticated;

-- A equipe (editor, autoria e colaboração) recebe as duas colunas por aqui, só das matérias que ela lê.
create or replace function public.news_staff_meta()
returns table (id uuid, created_by uuid, editors uuid[])
language plpgsql stable security definer set search_path = public
as $$
begin
    if not public.is_staff() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query
        select n.id, n.created_by, n.editors from public.news n
         where public.is_newsroom() or n.division = 'educa' or n.created_by = auth.uid() or auth.uid() = any (n.editors);
end;
$$;
revoke all on function public.news_staff_meta() from public, anon;
grant execute on function public.news_staff_meta() to authenticated;

-- A política de versões consultava news.created_by/editors numa subconsulta (ali o privilégio de
-- coluna vale): a mesma regra passa para uma função que lê as colunas com os direitos do dono.
create or replace function public.news_is_mine(p_news uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.news n
                    where n.id = p_news
                      and (n.created_by = (select auth.uid()) or (select auth.uid()) = any (n.editors))
                      and ((select public.is_newsroom()) or n.division = 'educa'))
$$;
revoke all on function public.news_is_mine(uuid) from public, anon;
grant execute on function public.news_is_mine(uuid) to authenticated;
drop policy if exists "versions: equipe le" on public.news_versions;
create policy "versions: equipe le" on public.news_versions
    for select to authenticated
    using ((select public.is_editor())
           or ((select public.is_staff()) and public.news_is_mine(news_id)));

-- ---------- 9. reports.attachment (legado) ----------
-- reports_protect (migração 18) sem a parte da coluna antiga; depois a coluna sai.
create or replace function public.reports_protect()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
    api boolean := coalesce(current_setting('role', true), 'none') in ('anon', 'authenticated');
    a jsonb;
    files jsonb := '[]'::jsonb;
    paths text[] := '{}';
    n int := 0;
begin
    for a in select e from jsonb_array_elements(coalesce(new.attachments, '[]'::jsonb)) e loop
        n := n + 1;
        paths := paths || (a ->> 'path');
        if new.anonymous then
            a := jsonb_set(a, '{name}', to_jsonb('anexo-' || n || coalesce(substring(a ->> 'path' from '(\.[a-z]+)$'), '')));
        end if;
        files := files || jsonb_build_array(a);
    end loop;
    if api and n > 0 and (select count(*) from storage.objects o
                           where o.bucket_id = 'report-files' and o.name = any (paths) and o.owner_id = auth.uid()::text)
                         <> (select count(distinct x) from unnest(paths) x) then
        raise exception 'JB: anexo inválido; envie os arquivos de novo' using errcode = '42501';
    end if;
    if new.anonymous then
        new.name := '';
        new.email := '';
        new.attachments := files;
        new.date := date_trunc('hour', now());
        if n > 0 then
            update storage.objects set owner = null, owner_id = null
             where bucket_id = 'report-files' and name = any (paths);
        end if;
    end if;
    return new;
end;
$$;
revoke all on function public.reports_protect() from public, anon, authenticated;

do $anexo$
begin
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'reports' and column_name = 'attachment') then
        if exists (select 1 from public.reports where attachment is not null) then
            raise notice 'JB: reports.attachment ainda tem dados de denúncias antigas; a coluna foi mantida';
        else
            alter table public.reports drop column attachment;
        end if;
    end if;
end;
$anexo$;
revoke insert on public.reports from authenticated;
grant insert (id, subject, story, anonymous, name, email, attachments) on public.reports to authenticated;

-- ---------- 10. Imagens e anexos órfãos ----------
-- Arquivos com mais de 1 dia que nenhuma matéria, versão, autor, perfil ou denúncia cita.
-- Só lista: o painel apaga pela API do Storage (o banco não apaga arquivos do Storage).
create or replace function public.storage_orphans()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare refs text;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    refs := concat_ws(' ',
        (select string_agg(concat_ws(' ', n.image, n.body, n.chart::text, n.people::text, n.timeline::text, n.updates::text), ' ') from public.news n),
        (select string_agg(v.snapshot::text, ' ') from public.news_versions v),
        (select string_agg(a.avatar, ' ') from public.authors a),
        (select string_agg(p.avatar, ' ') from public.profiles p));
    return jsonb_build_object(
        'news_images', coalesce((select jsonb_agg(o.name order by o.created_at)
            from storage.objects o
           where o.bucket_id = 'news-images' and o.created_at < now() - interval '1 day'
             and position(o.name in coalesce(refs, '')) = 0), '[]'::jsonb),
        'report_files', coalesce((select jsonb_agg(o.name order by o.created_at)
            from storage.objects o
           where o.bucket_id = 'report-files' and o.created_at < now() - interval '1 day'
             and not exists (select 1 from public.reports r, jsonb_array_elements(r.attachments) x where x ->> 'path' = o.name)), '[]'::jsonb));
end;
$$;
revoke all on function public.storage_orphans() from public, anon;
grant execute on function public.storage_orphans() to authenticated;
