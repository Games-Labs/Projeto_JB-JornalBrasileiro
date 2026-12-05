-- =====================================================================
-- Jornal Brasileiro (JB) — Migração 16: professor só no JB Educa
-- Rode no SQL Editor de um projeto que já tem as migrações 04 a 15. Idempotente (pode rodar de novo).
-- O mesmo conteúdo está no fim do 01_schema.sql (projeto novo).
--
-- Antes: is_staff() inclui o professor, e várias políticas de LEITURA usavam is_staff(); o professor
-- lia rascunhos, agendadas e versões de todas as divisões, os números de visitas do site e passava
-- pelo bloqueio do site (lockdown) como a redação. A ESCRITA dele já era limitada ao Educa
-- ("news: equipe cria/edita" exigem division = 'educa' para o professor) e continua igual.
--
-- Agora:
--   * is_newsroom() = admin, coordenador ou jornalista (a redação do jornal);
--   * news: o professor lê as publicadas (como todo mundo) e, fora isso, só o que é da divisão educa;
--   * news_versions: o professor só lê versões de materiais do Educa que ele criou ou editou;
--   * site_visits (audiência do site inteiro): só a redação;
--   * lockdown: só a redação passa pelo bloqueio. O professor continua vendo e editando os materiais
--     do Educa (para não parar o trabalho), e as listas de apoio do editor (autores, perfis da
--     equipe, tags) continuam como antes. Comentários, favoritos, denúncias, newsletter, RSS, visitas
--     e edição do próprio perfil ficam bloqueados para ele durante o lockdown, como para o leitor.
-- is_staff() NÃO muda: continua valendo para o que é da equipe toda (enviar imagens, criar tags,
-- ver perfis da equipe, editor). Nenhum dado é apagado.
-- =====================================================================

create or replace function public.is_newsroom()
returns boolean
language sql stable security definer set search_path = public
as $$
    select coalesce(public.my_role() in ('admin', 'coordenador', 'jornalista'), false)
$$;
revoke all on function public.is_newsroom() from public;
grant execute on function public.is_newsroom() to anon, authenticated;

-- ---------- Matérias: leitura ----------
drop policy if exists "news: ler publicadas ou equipe" on public.news;
create policy "news: ler publicadas ou equipe" on public.news
    for select to anon, authenticated
    using ((status = 'publicada' and date <= now())
           or (select public.is_newsroom())
           or ((select public.my_role()) = 'professor' and division = 'educa'));

drop policy if exists "lockdown: news" on public.news;
create policy "lockdown: news" on public.news
    as restrictive for select to anon, authenticated
    using ((not (select public.site_locked()))
           or (select public.is_newsroom())
           or ((select public.my_role()) = 'professor' and division = 'educa'));

drop policy if exists "versions: equipe le" on public.news_versions;
create policy "versions: equipe le" on public.news_versions
    for select to authenticated
    using ((select public.is_editor())
           or ((select public.is_staff())
               and exists (select 1 from public.news n
                            where n.id = news_versions.news_id
                              and (n.created_by = (select auth.uid()) or (select auth.uid()) = any (n.editors))
                              and ((select public.is_newsroom()) or n.division = 'educa'))));

-- ---------- Audiência do site inteiro: só a redação ----------
drop policy if exists "visits: equipe le" on public.site_visits;
create policy "visits: equipe le" on public.site_visits
    for select to authenticated
    using ((select public.is_newsroom()));

-- ---------- Lockdown: só a redação passa ----------
drop policy if exists "lockdown: comments" on public.comments;
create policy "lockdown: comments" on public.comments
    as restrictive for all to anon, authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()))
    with check ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "lockdown: favorites" on public.favorites;
create policy "lockdown: favorites" on public.favorites
    as restrictive for all to authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()))
    with check ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "lockdown: follows" on public.follows;
create policy "lockdown: follows" on public.follows
    as restrictive for all to authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()))
    with check ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "lockdown: newsletter" on public.newsletter;
create policy "lockdown: newsletter" on public.newsletter
    as restrictive for all to anon, authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()))
    with check ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "lockdown: profiles" on public.profiles;
create policy "lockdown: profiles" on public.profiles
    as restrictive for update to authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()))
    with check ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "lockdown: reports" on public.reports;
create policy "lockdown: reports" on public.reports
    as restrictive for all to anon, authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()))
    with check ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "lockdown: views" on public.news_views;
create policy "lockdown: views" on public.news_views
    as restrictive for select to anon, authenticated
    using ((not (select public.site_locked())) or (select public.is_newsroom()));

drop policy if exists "rss_items: ler de fontes aprovadas" on public.rss_items;
create policy "rss_items: ler de fontes aprovadas" on public.rss_items
    for select to anon, authenticated
    using (exists (select 1 from public.rss_sources s where s.id = rss_items.source_id and s.status = 'aprovada' and s.active)
           and ((not (select public.site_locked())) or (select public.is_newsroom())));

drop policy if exists "rss_sources: ler aprovadas" on public.rss_sources;
create policy "rss_sources: ler aprovadas" on public.rss_sources
    for select to anon, authenticated
    using (status = 'aprovada' and active and ((not (select public.site_locked())) or (select public.is_newsroom())));

-- Anexos de denúncia: o bloqueio do site também vale para o envio do professor
create or replace function public.report_upload_ok()
returns boolean
language sql stable security definer set search_path = public
as $$
    select public.account_ok()
       and (not public.site_locked() or public.is_newsroom())
       and (select count(*) from storage.objects o
             where o.bucket_id = 'report-files' and o.owner_id = (select auth.uid())::text
               and o.created_at > now() - interval '10 minutes') < 20;
$$;
