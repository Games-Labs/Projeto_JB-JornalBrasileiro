-- =====================================================================
-- Jornal Brasileiro (JB) — Migração 18: anonimato das denúncias garantido pelo banco
-- Rode no SQL Editor de um projeto que já tem as migrações 04 a 17. Idempotente (pode rodar de novo).
-- O mesmo conteúdo está no fim do 01_schema.sql (projeto novo).
--
-- A tabela reports não tem a conta de quem enviou, mas uma denúncia "anônima" ainda deixava rastros:
--   1. nome e e-mail: o site os esvazia, mas o banco aceitava preenchidos;
--   2. anexos: o Storage grava o dono do arquivo (owner/owner_id = a conta);
--   3. o nome original do arquivo (pode ter o nome da pessoa, sobretudo em PDF);
--   4. o passe do CAPTCHA (captcha_passes: conta + hora de uso igual à hora da denúncia);
--   5. a hora exata, cruzável com outros registros com hora (ex.: logins na auditoria).
-- Agora, no INSERT (gatilho reports_protect, antes da gravação):
--   * em toda denúncia: cada anexo precisa ser um arquivo do bucket report-files enviado pela própria
--     conta (não dá para anexar o arquivo de outra pessoa nem um caminho inventado);
--   * na anônima: nome e e-mail ficam vazios (e um check impede o contrário), os anexos perdem o
--     dono no Storage e passam a se chamar "anexo-1.pdf"…, a hora é arredondada para a hora cheia;
--   * o passe do CAPTCHA de denúncia é apagado ao ser usado (não fica conta + hora).
-- Denúncias identificadas continuam com nome e e-mail que a pessoa escolheu informar.
-- Continua: só coordenação/admin leem as denúncias e os anexos (bucket privado, links temporários).
-- Limite conhecido: os registros de acesso da plataforma (Supabase/Cloudflare) guardam quem fez cada
-- requisição; só quem administra o projeto nos painéis vê. PDF pode ter o nome do autor nos
-- metadados internos (o site avisa; imagens são redesenhadas no navegador, sem EXIF).
-- =====================================================================

alter table public.reports drop constraint if exists reports_anonymous_blank;
alter table public.reports add constraint reports_anonymous_blank check (not anonymous or (name = '' and email = ''));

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
        if new.attachment is not null and new.attachment ? 'name' then
            new.attachment := jsonb_set(new.attachment, '{name}', '"anexo"');
        end if;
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

drop trigger if exists reports_protect on public.reports;
create trigger reports_protect
    before insert on public.reports
    for each row execute function public.reports_protect();

-- CAPTCHA: o passe de denúncia some ao ser usado (o de comentário continua marcado como usado)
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
    if act = 'report' then
        delete from public.captcha_passes where id = pid;
    else
        update public.captcha_passes set used_at = now() where id = pid;
    end if;
    return new;
end;
$$;
