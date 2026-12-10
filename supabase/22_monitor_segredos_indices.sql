-- =====================================================================
-- JB — Migração 22: monitor dos segredos e do RSS automático + índices sugeridos pelo Advisor
-- Idempotente. Rode depois da 21. Não muda nada no site (pode ser aplicada a qualquer momento).
--  * secrets_watch(), de hora em hora pelo pg_cron (minuto 17):
--      - pergunta ao próprio site (GET /api/verify e /api/push, endereço tirado do Vault
--        jb_push_hook_url) se o segredo do Cloudflare é igual ao do Vault; a resposta é lida na
--        rodada seguinte (o pg_net é assíncrono);
--      - confere se o RSS automático está andando (fonte aprovada e ativa sem sincronizar há 3 h);
--      - em caso de problema, avisa os administradores (sino + push) no máximo 1 vez por dia por item.
--    O estado fica em secret_checks (sem acesso pela API).
--  * Índices nas chaves estrangeiras account_bans.created_by, ip_blocks.source_user e
--    mfa_recoveries.approved_by.
-- =====================================================================

create index if not exists account_bans_created_by_idx on public.account_bans (created_by);
create index if not exists ip_blocks_source_user_idx on public.ip_blocks (source_user);
create index if not exists mfa_recoveries_approved_by_idx on public.mfa_recoveries (approved_by);

create table if not exists public.secret_checks (
    kind        text primary key,
    request_id  bigint,
    sent_at     timestamptz,
    checked_at  timestamptz,
    last_ok_at  timestamptz,
    last_status text not null default ''
);
alter table public.secret_checks enable row level security;
revoke all on public.secret_checks from public, anon, authenticated;

create or replace function public.secrets_watch()
returns void
language plpgsql security definer set search_path = public
as $$
declare
    base text := regexp_replace(coalesce((select v.decrypted_secret from vault.decrypted_secrets v where v.name = 'jb_push_hook_url'), ''), '/api/push$', '');
    r public.secret_checks;
    resp record;
    body jsonb;
    problem text;
    k text;
    req bigint;
    late int;
begin
    -- 1. Respostas da rodada anterior (CAPTCHA e push)
    for r in select * from public.secret_checks where request_id is not null loop
        select h.status_code, h.content, h.timed_out, h.error_msg into resp from net._http_response h where h.id = r.request_id;
        if not found then
            if r.sent_at > now() - interval '2 hours' then continue; end if;   -- ainda sem resposta
            problem := 'o site não respondeu à conferência';
        else
            problem := null;
            body := null;
            begin body := resp.content::jsonb; exception when others then body := null; end;
            if resp.status_code is distinct from 200 or body is null then
                problem := 'o site respondeu ' || coalesce(resp.status_code::text, coalesce(resp.error_msg, 'sem resposta'));
            elsif body -> 'matches' = 'false'::jsonb then
                problem := 'o segredo do Cloudflare é diferente do Vault';
            elsif body -> 'configured' = 'false'::jsonb
                  and public.vault_secret(case r.kind when 'captcha' then 'jb_captcha_hook_secret' else 'jb_push_hook_secret' end) is not null then
                problem := 'o segredo está no Vault mas falta no Cloudflare';
            end if;
        end if;
        update public.secret_checks
           set request_id = null, checked_at = now(), last_status = coalesce(problem, 'ok'),
               last_ok_at = case when problem is null then now() else last_ok_at end
         where kind = r.kind;
        if problem is not null and public.rate_take('alert:secret:' || r.kind, 'admins', 1, interval '1 day') then
            perform public.notify_admins(
                case r.kind when 'captcha' then 'CAPTCHA: ' else 'Push: ' end || problem,
                case r.kind when 'captcha' then 'Comentários, denúncias e newsletter podem estar sendo recusados. '
                            else 'Os avisos com o site fechado podem não estar chegando. ' end ||
                'Confira a aba Segurança e o passo a passo do DEPLOY (valores idênticos e novo deploy).',
                'pages/admin-seguranca.html');
        end if;
    end loop;

    -- 2. RSS automático parado (só quando está configurado no Vault)
    if public.vault_secret('jb_rss_hook_secret') is not null then
        select count(*) into late from public.rss_sources s
         where s.status = 'aprovada' and s.active
           and coalesce(s.last_sync_at, s.approved_at, s.created_at) < now() - interval '3 hours';
        insert into public.secret_checks (kind, checked_at, last_status, last_ok_at)
        values ('rss', now(), case when late > 0 then late || ' fonte(s) sem sincronizar há 3 h' else 'ok' end, case when late = 0 then now() end)
        on conflict (kind) do update set checked_at = excluded.checked_at, last_status = excluded.last_status,
            last_ok_at = coalesce(excluded.last_ok_at, public.secret_checks.last_ok_at);
        if late > 0 and public.rate_take('alert:secret:rss', 'admins', 1, interval '1 day') then
            perform public.notify_admins('RSS automático parado',
                late || ' fonte(s) aprovada(s) sem sincronizar há mais de 3 horas. Confira RSS_HOOK_SECRET no Cloudflare (igual a jb_rss_hook_secret no Vault) e o último erro em Integrações RSS.',
                'pages/admin-rss.html');
        end if;
    end if;

    -- 3. Nova rodada de conferência (sem o endereço do site ou sem pg_net, não faz nada)
    if base !~ '^https://[a-z0-9.-]+(:[0-9]+)?$' or to_regprocedure('net.http_get(text,jsonb,jsonb,integer)') is null then
        return;
    end if;
    foreach k in array array['captcha', 'push'] loop
        req := net.http_get(url := base || case k when 'captcha' then '/api/verify' else '/api/push' end, timeout_milliseconds := 15000);
        insert into public.secret_checks (kind, request_id, sent_at) values (k, req, now())
        on conflict (kind) do update set request_id = excluded.request_id, sent_at = excluded.sent_at;
    end loop;
exception when others then
    raise warning 'JB secrets_watch: %', sqlerrm;
end;
$$;
revoke all on function public.secrets_watch() from public, anon, authenticated;

do $cron$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('jb-secrets-watch', '17 * * * *', 'select public.secrets_watch()');
    else
        raise notice 'JB: pg_cron indisponível; o monitor dos segredos não foi agendado';
    end if;
end;
$cron$;
