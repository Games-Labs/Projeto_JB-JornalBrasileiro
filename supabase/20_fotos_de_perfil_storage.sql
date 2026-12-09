-- =====================================================================
-- JB — Migração 20: foto de perfil no Storage (bucket público "avatars")
-- Idempotente. Rode depois da 19. O site novo funciona com e sem ela: sem o bucket, a foto
-- continua indo como data URL para profiles.avatar (como antes).
--  * Bucket "avatars" (público, 300 KB, JPEG/PNG/WebP). Cada conta só envia e apaga na própria
--    pasta ("<id da conta>/arquivo.jpg"), com a conta liberada e o site aberto (ou a redação).
--  * profiles.avatar aceita '' , a data URL antiga (fotos já gravadas) ou o caminho do arquivo
--    na pasta da PRÓPRIA conta ("<id>/<nome>.jpg"). O endereço completo é montado pelo site
--    (o banco não guarda o domínio do projeto).
--  * storage_orphans() passa a listar também fotos de perfil sem uso.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 307200, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "avatars: dono envia" on storage.objects;
create policy "avatars: dono envia" on storage.objects
    for insert to authenticated
    with check (bucket_id = 'avatars'
                and (storage.foldername(name))[1] = (select auth.uid())::text
                and (select public.account_ok())
                and ((not (select public.site_locked())) or (select public.is_newsroom())));
-- listar/apagar: a própria pasta (o Storage pede SELECT para apagar); a coordenação limpa órfãos
drop policy if exists "avatars: dono lista" on storage.objects;
create policy "avatars: dono lista" on storage.objects
    for select to authenticated
    using (bucket_id = 'avatars' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_editor())));
drop policy if exists "avatars: dono apaga" on storage.objects;
create policy "avatars: dono apaga" on storage.objects
    for delete to authenticated
    using (bucket_id = 'avatars' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_editor())));

alter table public.profiles drop constraint if exists profiles_avatar_format;
alter table public.profiles add constraint profiles_avatar_format
    check (avatar = ''
           or avatar ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$'
           or avatar ~ ('^' || id::text || '/[A-Za-z0-9_-]{1,40}\.(jpg|png|webp)$'));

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
             and not exists (select 1 from public.reports r, jsonb_array_elements(r.attachments) x where x ->> 'path' = o.name)), '[]'::jsonb),
        'avatars', coalesce((select jsonb_agg(o.name order by o.created_at)
            from storage.objects o
           where o.bucket_id = 'avatars' and o.created_at < now() - interval '1 day'
             and not exists (select 1 from public.profiles p where p.avatar = o.name)), '[]'::jsonb));
end;
$$;
revoke all on function public.storage_orphans() from public, anon;
grant execute on function public.storage_orphans() to authenticated;
