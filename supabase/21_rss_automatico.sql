-- =====================================================================
-- JB — Migração 21: sincronização automática das fontes RSS (a cada hora)
-- Idempotente. Rode depois da 20. Sem os segredos abaixo nada muda (a sincronização continua
-- manual pelo painel).
--  * pg_cron chama public.rss_cron() a cada hora (minuto 7). Ela manda um POST para a Function
--    /api/rss do site com o segredo jb_rss_hook_secret (cabeçalho X-JB-Hook); a Function pede as
--    fontes vencidas (rss_due), baixa cada feed com os mesmos limites de sempre e grava por
--    rss_store_hook. Tudo confere o segredo; o Vault guarda o endereço e o segredo.
--  * rss_store (chamada pelo painel) passa a ficar na auditoria ("rss.sync").
-- Segredos (veja docs/DEPLOY.md):
--   select vault.create_secret('https://SEU-SITE.pages.dev/api/rss', 'jb_rss_hook_url');
--   select vault.create_secret('<valor aleatório, 32+ caracteres>', 'jb_rss_hook_secret');
--   e no Cloudflare: RSS_HOOK_SECRET = o mesmo valor (publique de novo).
-- =====================================================================

-- Gravação comum (sem conferir quem chama: só as funções abaixo a usam)
create or replace function public.rss_store_items(p_id uuid, p_items jsonb, p_title text default '', p_error text default '')
returns int
language plpgsql security definer set search_path = public
as $$
declare it jsonb; n int := 0; pub timestamptz; t text; l text;
begin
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
revoke all on function public.rss_store_items(uuid, jsonb, text, text) from public, anon, authenticated;

-- Pelo painel (coordenação): agora com registro na auditoria
create or replace function public.rss_store(p_id uuid, p_items jsonb, p_title text default '', p_error text default '')
returns int
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    n := public.rss_store_items(p_id, p_items, p_title, p_error);
    perform public.audit('rss.sync', 'rss', p_id::text,
                         coalesce((select s.title from public.rss_sources s where s.id = p_id), ''),
                         jsonb_build_object('items', n, 'error', left(coalesce(p_error, ''), 120)));
    return n;
end;
$$;
revoke all on function public.rss_store(uuid, jsonb, text, text) from public, anon;
grant execute on function public.rss_store(uuid, jsonb, text, text) to authenticated;

-- Pela Function, com o segredo: fontes vencidas (no máximo 5 por vez, a mais atrasada primeiro)
create or replace function public.rss_due(p_secret text)
returns table (id uuid, url text)
language plpgsql security definer set search_path = public
as $$
declare s text := public.vault_secret('jb_rss_hook_secret');
begin
    if s is null or p_secret is null or p_secret <> s then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query
        select r.id, r.url from public.rss_sources r
         where r.status = 'aprovada' and r.active and (r.last_sync_at is null or r.last_sync_at < now() - interval '50 minutes')
         order by r.last_sync_at nulls first
         limit 5;
end;
$$;
revoke all on function public.rss_due(text) from public;
grant execute on function public.rss_due(text) to anon, authenticated;

create or replace function public.rss_store_hook(p_secret text, p_id uuid, p_items jsonb, p_title text default '', p_error text default '')
returns int
language plpgsql security definer set search_path = public
as $$
declare s text := public.vault_secret('jb_rss_hook_secret');
begin
    if s is null or p_secret is null or p_secret <> s then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return public.rss_store_items(p_id, p_items, p_title, p_error);
end;
$$;
revoke all on function public.rss_store_hook(text, uuid, jsonb, text, text) from public;
grant execute on function public.rss_store_hook(text, uuid, jsonb, text, text) to anon, authenticated;

-- Chamada pelo pg_cron: avisa a Function (sem segredos ou sem pg_net, não faz nada)
create or replace function public.rss_cron()
returns void
language plpgsql security definer set search_path = public
as $$
declare
    hook text := (select v.decrypted_secret from vault.decrypted_secrets v where v.name = 'jb_rss_hook_url');
    secret text := public.vault_secret('jb_rss_hook_secret');
begin
    if hook is null or secret is null or hook !~ '^https://[a-z0-9.-]+(:[0-9]+)?/api/rss$'
       or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null
       or not exists (select 1 from public.rss_sources r where r.status = 'aprovada' and r.active) then
        return;
    end if;
    perform net.http_post(url := hook, body := jsonb_build_object('cron', true), params := '{}'::jsonb,
                          headers := jsonb_build_object('Content-Type', 'application/json', 'X-JB-Hook', secret),
                          timeout_milliseconds := 30000);
exception when others then
    raise warning 'JB rss_cron: %', sqlerrm;
end;
$$;
revoke all on function public.rss_cron() from public, anon, authenticated;

-- Agendamento (pg_cron). Sem a extensão disponível, a sincronização continua manual.
do $cron$
begin
    begin
        create extension if not exists pg_cron;
    exception when others then
        raise notice 'JB: pg_cron indisponível (%); a sincronização RSS continua manual', sqlerrm;
        return;
    end;
    perform cron.schedule('jb-rss-sync', '7 * * * *', 'select public.rss_cron()');
end;
$cron$;
