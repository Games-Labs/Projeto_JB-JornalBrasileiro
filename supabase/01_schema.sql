-- =====================================================================
-- JB — Schema do Supabase (tabelas, RLS, funções)
-- Rode UMA vez no painel: SQL Editor > New query > cole tudo > Run.
-- É seguro rodar de novo em um projeto vazio; em projeto já usado,
-- apague as tabelas antes (veja docs/DEPLOY.md).
-- =====================================================================

-- ---------- Perfis (1:1 com auth.users) ----------
create table public.profiles (
    id         uuid primary key references auth.users(id) on delete cascade,
    name       text not null check (char_length(name) between 1 and 120),
    -- Cargos: admin (só pelo SQL Editor) > coordenador > jornalista > leitor (padrão)
    role       text not null default 'leitor' constraint profiles_role_check check (role in ('admin', 'coordenador', 'jornalista', 'leitor')),
    bio        text not null default '' check (char_length(bio) <= 1000),
    city       text not null default '' check (char_length(city) <= 120),
    interests  text[] not null default '{}' check (cardinality(interests) <= 20),
    avatar     text not null default '' check (char_length(avatar) <= 300000)
               -- só data URL de imagem (o site recorta e reduz para JPEG 256 px); nada de URL externa ou SVG
               constraint profiles_avatar_format check (avatar = '' or avatar ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
    created_at timestamptz not null default now(),
    age_verified_at timestamptz,  -- idade mínima confirmada (cadastro ou confirm_age); a data de nascimento não é guardada
    -- Selos de perfil (independentes do cargo); só coordenador/admin mudam, por set_member_badges
    badges     text[] not null default '{}'
               constraint profiles_badges_check check (badges <@ array['colaborador', 'apoiador', 'ajudante', 'reporter']::text[] and cardinality(badges) <= 4)
);

-- Idade mínima para ter conta (supabase/08_seguranca.sql explica as regras de segurança)
create or replace function public.min_age()
returns int
language sql immutable set search_path = ''
as $$ select 16 $$;

-- Devolve o cargo de quem está logado SÓ se a conta está liberada nesta sessão:
--   idade confirmada E (sessão aal2 OU leitor sem MFA ativado). Senão, null.
-- Todas as políticas usam esta função (direto ou por is_staff/is_editor/is_admin).
create or replace function public.my_role()
returns text
language sql stable security definer set search_path = public
as $$
    select p.role from public.profiles p
     where p.id = (select auth.uid())
       and p.age_verified_at is not null
       and (coalesce((select auth.jwt() ->> 'aal'), 'aal1') = 'aal2'
            or (p.role = 'leitor'
                and not exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status = 'verified')));
$$;
create or replace function public.account_ok()
returns boolean
language sql stable security definer set search_path = public
as $$ select public.my_role() is not null $$;
create or replace function public.is_staff()
returns boolean
language sql stable security definer set search_path = public
as $$ select coalesce(public.my_role() in ('admin', 'coordenador', 'jornalista'), false) $$;
create or replace function public.is_editor()
returns boolean
language sql stable security definer set search_path = public
as $$ select coalesce(public.my_role() in ('admin', 'coordenador'), false) $$;
create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$ select coalesce(public.my_role() = 'admin', false) $$;

-- ---------- Modo lockdown (aba Segurança do painel): estado do site ----------
-- Com lockdown ligado, o banco só entrega conteúdo para a equipe (políticas "lockdown: ..." no fim).
create table public.site_settings (
    id               int primary key default 1 constraint site_settings_single check (id = 1),
    lockdown         boolean not null default false,
    lockdown_message text not null default '' check (char_length(lockdown_message) <= 500),
    changed_at       timestamptz,
    changed_by_name  text not null default ''
);
insert into public.site_settings (id) values (1) on conflict (id) do nothing;
create or replace function public.site_locked()
returns boolean
language sql stable security definer set search_path = public
as $$ select coalesce((select s.lockdown from public.site_settings s where s.id = 1), false) $$;


-- Antes de criar a conta: confere a data de nascimento enviada pelo cadastro e a descarta.
-- Sem data (Google, convite) a conta nasce sem idade confirmada e só grava algo depois de
-- confirm_age(). Data inválida ou menor de 16: o cadastro é recusado.
create or replace function public.check_signup_age()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare b date;
begin
    if public.site_locked() then   -- modo lockdown: cadastros suspensos
        raise exception 'JB: cadastros suspensos (modo lockdown)' using errcode = '42501';
    end if;
    new.raw_user_meta_data := coalesce(new.raw_user_meta_data, '{}'::jsonb) - 'jb_age_ok';
    if new.raw_user_meta_data ? 'birth_date' then
        begin
            b := (new.raw_user_meta_data ->> 'birth_date')::date;
        exception when others then
            b := null;
        end;
        new.raw_user_meta_data := new.raw_user_meta_data - 'birth_date';
        if b is null or b < date '1900-01-01' or b > (current_date - make_interval(years => public.min_age()))::date then
            raise exception 'JB: idade mínima de % anos', public.min_age() using errcode = '22023';
        end if;
        new.raw_user_meta_data := new.raw_user_meta_data || '{"jb_age_ok": true}'::jsonb;
    end if;
    return new;
end;
$$;
drop trigger if exists check_signup_age on auth.users;
create trigger check_signup_age
    before insert on auth.users
    for each row execute function public.check_signup_age();

-- Cria o perfil (role sempre 'leitor'); a idade vem confirmada se o cadastro a validou.
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    insert into public.profiles (id, name, age_verified_at)
    values (
        new.id,
        left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'name'), ''), nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''), split_part(new.email, '@', 1)), 120),
        case when new.raw_user_meta_data ->> 'jb_age_ok' = 'true' then now() end
    );
    return new;
end;
$$;


create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- O cargo só muda pelo SQL Editor ou pela função set_member_role (que roda como dono do banco).
-- SECURITY INVOKER de propósito: current_user é 'authenticated' quando a mudança vem da API.
create or replace function public.protect_profile_role()
returns trigger
language plpgsql security invoker set search_path = public
as $$
begin
    if new.role is distinct from old.role and current_user in ('anon', 'authenticated') then
        new.role := old.role;
    end if;
    return new;
end;
$$;

create trigger profiles_protect_role
    before update on public.profiles
    for each row execute function public.protect_profile_role();

-- ---------- Notícias ----------
create table public.news (
    id        uuid primary key default gen_random_uuid(),
    category  text not null check (category in (
                  'politica','economia','esportes','investigacao','tecnologia','infraestrutura',
                  'brasil','mundo','educacao','saude','meioambiente','cultura')),
    title     text not null check (char_length(title) between 1 and 300),
    subtitle  text not null default '' check (char_length(subtitle) <= 600),
    image     text not null default '' check (char_length(image) <= 1500000)  -- caminho local, URL https ou data URL de imagem
              constraint news_image_format check (image = '' or image ~ '^(assets/img/[A-Za-z0-9_-][A-Za-z0-9._-]*|https://[^[:space:]"''<>\\]+|data:image/(jpeg|png|webp|gif);base64,[A-Za-z0-9+/]+={0,2})$'),
    author    text not null default 'Redação JB' check (char_length(author) <= 120),
    body      jsonb not null default '[]'::jsonb check (jsonb_typeof(body) = 'array'),  -- lista de parágrafos
    status    text not null default 'rascunho' check (status in ('rascunho','revisao','aprovada','publicada','arquivada')),
    featured  boolean not null default false,
    date      timestamptz not null default now(),   -- data de publicação; no futuro = agendada
    -- Tipo de conteúdo: separa notícia, reportagem, análise, opinião etc.
    kind        text not null default 'noticia' check (kind in ('noticia','reportagem','analise','opiniao','editorial','entrevista','checagem','aovivo')),
    verdict     text check (verdict is null or verdict in ('verdadeiro','falso','impreciso','fora_de_contexto')),  -- verificação de fatos
    live        boolean not null default false,             -- cobertura ao vivo ainda em andamento
    sources     jsonb not null default '[]'::jsonb,         -- [{label, url}] fontes e referências
    corrections jsonb not null default '[]'::jsonb,         -- [{date, text}] correções editoriais
    updates     jsonb not null default '[]'::jsonb,         -- [{date, text, author}] atualizações ao vivo
    timeline    jsonb not null default '[]'::jsonb,         -- [{when, text}] cronologia (investigações)
    people      jsonb not null default '[]'::jsonb,         -- [{name, role}] personagens envolvidos
    chart       jsonb,                                      -- {type, title, unit, source, items:[{label, value}]}
    video       text not null default ''                    -- vídeo do YouTube: ID (11) ou 'channel:UC…' (live do canal)
                constraint news_video_format check (video = '' or video ~ '^[A-Za-z0-9_-]{11}$' or video ~ '^channel:UC[A-Za-z0-9_-]{22}$'),
    updated_at  timestamptz,                                -- definida só pelo banco (gatilho)
    created_by  uuid references public.profiles(id) on delete set null,   -- quem criou (gatilho news_set_creator)
    coauthors   text[] not null default '{}'                -- coautores (aparecem na assinatura junto com author)
                constraint news_coauthors_check check (cardinality(coauthors) <= 10 and array_position(coauthors, null) is null and char_length(array_to_string(coauthors, '')) <= 1200),
    editors     uuid[] not null default '{}'                -- jornalistas que também podem editar (gatilho news_set_editors)
                constraint news_editors_check check (cardinality(editors) <= 10 and array_position(editors, null) is null),
    constraint news_extras_check check (
        jsonb_typeof(sources) = 'array' and pg_column_size(sources) <= 20000
        and jsonb_typeof(corrections) = 'array' and pg_column_size(corrections) <= 20000
        and jsonb_typeof(updates) = 'array' and pg_column_size(updates) <= 200000
        and jsonb_typeof(timeline) = 'array' and pg_column_size(timeline) <= 20000
        and jsonb_typeof(people) = 'array' and pg_column_size(people) <= 20000
        and (chart is null or (jsonb_typeof(chart) = 'object' and pg_column_size(chart) <= 10000)))
);
create index news_status_date_idx on public.news (status, date desc);
create index news_created_by_idx on public.news (created_by);
create index news_editors_idx on public.news using gin (editors);

-- ---------- Autores (jornalistas e colunistas) ----------
create table public.authors (
    id         uuid primary key default gen_random_uuid(),
    name       text not null unique check (char_length(trim(name)) between 1 and 120),
    role       text not null default 'Repórter' check (char_length(role) <= 80),
    bio        text not null default '' check (char_length(bio) <= 1000),
    avatar     text not null default '' check (char_length(avatar) <= 2000)    -- URL https (Storage) ou caminho local
               constraint authors_avatar_format check (avatar = '' or avatar ~ '^(assets/img/[A-Za-z0-9_-][A-Za-z0-9._-]*|https://[^[:space:]"''<>\\]+)$'),
    columnist  boolean not null default false,
    official   boolean not null default false,   -- perfil oficial da redação: ganha o selo do JB
    created_at timestamptz not null default now()
);

-- ---------- Versões das matérias ----------
create table public.news_versions (
    id          bigint generated always as identity primary key,
    news_id     uuid not null references public.news(id) on delete cascade,
    replaced_at timestamptz not null default now(),
    replaced_by text not null default '',
    snapshot    jsonb not null
);
create index news_versions_news_idx on public.news_versions (news_id, replaced_at desc);

-- Antes de cada edição: se o conteúdo mudou, guarda a versão anterior (mantém as 20 últimas)
-- e marca a data de atualização. Mudanças só de status/manchete não contam como edição.
create or replace function public.news_track_changes()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if (new.title, new.subtitle, new.body, new.image, new.author, new.category, new.kind, new.verdict,
        new.sources, new.timeline, new.people, new.chart, new.video, new.coauthors)
       is distinct from
       (old.title, old.subtitle, old.body, old.image, old.author, old.category, old.kind, old.verdict,
        old.sources, old.timeline, old.people, old.chart, old.video, old.coauthors) then
        insert into public.news_versions (news_id, replaced_by, snapshot)
        values (old.id,
                coalesce((select left(p.name, 120) from public.profiles p where p.id = auth.uid()), ''),
                jsonb_build_object('title', old.title, 'subtitle', old.subtitle, 'body', old.body, 'image', old.image,
                                   'author', old.author, 'category', old.category, 'kind', old.kind, 'verdict', old.verdict,
                                   'sources', old.sources, 'timeline', old.timeline, 'people', old.people, 'chart', old.chart,
                                   'video', old.video, 'coauthors', to_jsonb(old.coauthors)));
        delete from public.news_versions
         where news_id = old.id
           and id not in (select id from public.news_versions where news_id = old.id order by replaced_at desc, id desc limit 20);
        new.updated_at := now();
    elsif (new.updates, new.corrections) is distinct from (old.updates, old.corrections) then
        new.updated_at := now();
    else
        new.updated_at := old.updated_at;   -- o cliente não define esta data
    end if;
    return new;
end;
$$;

create trigger news_track_changes
    before update on public.news
    for each row execute function public.news_track_changes();

-- Notícia nova nunca chega com data de atualização.
create or replace function public.news_clear_updated()
returns trigger
language plpgsql set search_path = public
as $$
begin
    new.updated_at := null;
    return new;
end;
$$;
create trigger news_clear_updated
    before insert on public.news
    for each row execute function public.news_clear_updated();

-- Pela API, o criador é sempre quem está logado e não muda depois (o SQL Editor pode ajustar).
create or replace function public.news_set_creator()
returns trigger
language plpgsql set search_path = public
as $$
begin
    if tg_op = 'INSERT' then
        if auth.uid() is not null then new.created_by := auth.uid(); end if;
    elsif auth.uid() is not null then
        new.created_by := old.created_by;
    end if;
    return new;
end;
$$;

create trigger news_set_creator
    before insert or update on public.news
    for each row execute function public.news_set_creator();

-- Pela API, só quem criou a matéria (ou coordenador/admin) muda a lista de colaboradores de edição.
-- (roda depois de news_set_creator: os gatilhos BEFORE seguem a ordem alfabética do nome)
create or replace function public.news_set_editors()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if tg_op = 'UPDATE' and auth.uid() is not null and not public.is_editor()
       and auth.uid() is distinct from old.created_by then
        new.editors := old.editors;
    end if;
    new.editors := coalesce((select array_agg(distinct e) from unnest(new.editors) e
                              where e is not null and e is distinct from new.created_by), '{}');
    return new;
end;
$$;
create trigger news_set_editors
    before insert or update on public.news
    for each row execute function public.news_set_editors();

-- ---------- Comentários ----------
create table public.comments (
    id      uuid primary key default gen_random_uuid(),
    news_id uuid not null references public.news(id) on delete cascade,
    user_id uuid references auth.users(id) on delete set null,
    name    text not null check (char_length(trim(name)) between 1 and 80),
    text    text not null check (char_length(trim(text)) between 1 and 2000),
    date    timestamptz not null default now(),
    edited_at timestamptz                          -- última edição pelo autor (gatilho comments_protect_update)
);
create index comments_news_idx on public.comments (news_id, date desc);
create index comments_user_idx on public.comments (user_id);

-- Comentário de usuário logado sempre fica no nome e na autoria da própria conta.
create or replace function public.comments_set_author()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if auth.uid() is not null then
        new.user_id := auth.uid();
        new.name := coalesce((select left(p.name, 80) from public.profiles p where p.id = auth.uid()), new.name);
    end if;
    return new;
end;
$$;

create trigger comments_set_author
    before insert on public.comments
    for each row execute function public.comments_set_author();

-- Pela API, numa edição só o texto muda (as outras colunas voltam ao valor antigo) e edited_at
-- é a hora do banco. No SQL Editor (sem auth.uid()) nada é forçado.
create or replace function public.comments_protect_update()
returns trigger
language plpgsql set search_path = public
as $$
begin
    if auth.uid() is not null then
        new.id := old.id; new.news_id := old.news_id; new.user_id := old.user_id;
        new.name := old.name; new.date := old.date;
        if new.text is distinct from old.text then new.edited_at := now(); else new.edited_at := old.edited_at; end if;
    end if;
    return new;
end;
$$;
create trigger comments_protect_update
    before update on public.comments
    for each row execute function public.comments_protect_update();

-- ---------- Denúncias / pautas ----------
-- Anexos: [{path: "<uuid>/<uuid>.jpg|webp|png|pdf", name, size, type}] no bucket privado report-files (até 6)
create or replace function public.report_attachments_ok(a jsonb)
returns boolean
language sql immutable set search_path = ''
as $$
    select case when a is null or jsonb_typeof(a) <> 'array' then false
                else jsonb_array_length(a) <= 6 and pg_column_size(a) <= 6000
                     and not exists (select 1 from jsonb_array_elements(a) e
                                      where jsonb_typeof(e) <> 'object'
                                         or coalesce(e ->> 'path', '') !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|webp|png|pdf)$'
                                         or char_length(coalesce(e ->> 'name', '')) > 200) end;
$$;
create table public.reports (
    id         uuid primary key default gen_random_uuid(),
    subject    text not null check (char_length(trim(subject)) between 1 and 200),
    story      text not null check (char_length(trim(story)) between 1 and 8000),
    anonymous  boolean not null default false,
    name       text not null default '' check (char_length(name) <= 120),
    email      text not null default '' check (char_length(email) <= 200),
    attachment jsonb check (attachment is null or (jsonb_typeof(attachment) = 'object' and pg_column_size(attachment) <= 1024)),  -- legado: só metadados {name,size}
    attachments jsonb not null default '[]'::jsonb constraint reports_attachments_check check (public.report_attachments_ok(attachments)),
    date       timestamptz not null default now()
);

-- ---------- Newsletter ----------
create table public.newsletter (
    email      text primary key check (char_length(email) <= 200 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    created_at timestamptz not null default now()
);

-- ---------- Visualizações (ranking "Mais lidas") ----------
create table public.news_views (
    news_id uuid primary key references public.news(id) on delete cascade,
    count   bigint not null default 0
);

-- ---------- Favoritos (só usuários logados) ----------
create table public.favorites (
    user_id    uuid not null references auth.users(id) on delete cascade,
    news_id    uuid not null references public.news(id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (user_id, news_id)
);
create index favorites_news_idx on public.favorites (news_id);

-- ---------- Funções chamadas pelo site ----------
-- Conta uma leitura (somente de matéria publicada). Visitantes não escrevem direto na tabela.
create or replace function public.hit_news(p_id uuid)
returns void
language sql security definer set search_path = public
as $$
    insert into public.news_views (news_id, count)
    select id, 1 from public.news where id = p_id and status = 'publicada' and date <= now() and not public.site_locked()
    on conflict (news_id) do update set count = public.news_views.count + 1;
$$;

-- Exclusão da própria conta (a API do navegador não consegue apagar auth.users sozinha).
-- Excluir a própria conta: se a pessoa ativou o MFA, só com a sessão verificada (aal2).
create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = public
as $$
begin
    if auth.uid() is null then
        raise exception 'not authenticated';
    end if;
    if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2'
       and exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') then
        raise exception 'confirme a verificação em duas etapas antes de excluir a conta' using errcode = '42501';
    end if;
    perform public.audit('account.deleted', 'profile', auth.uid()::text, '', '{}'::jsonb);
    delete from auth.users where id = auth.uid();
end;
$$;

-- ---------- Hierarquia da redação e perfis públicos ----------
-- Registro das mudanças de cargo feitas pelo painel (só set_member_role grava).
create table public.role_changes (
    id              bigint generated always as identity primary key,
    target_id       uuid references public.profiles(id) on delete set null,
    target_name     text not null default '',
    old_role        text not null,
    new_role        text not null,
    changed_by      uuid references public.profiles(id) on delete set null,
    changed_by_name text not null default '',
    changed_at      timestamptz not null default now()
);
create index role_changes_at_idx on public.role_changes (changed_at desc);
create index role_changes_target_idx on public.role_changes (target_id);
create index role_changes_by_idx on public.role_changes (changed_by);

-- Perfil público: só nome, foto, bio, cargo, selos e data de entrada (nunca e-mail, cidade ou
-- interesses). Com o site em lockdown, só a equipe enxerga.
create or replace function public.public_profile(p_id uuid)
returns table (id uuid, name text, role text, bio text, avatar text, created_at timestamptz, badges text[])
language sql stable security definer set search_path = public
as $$
    select p.id, p.name, p.role, p.bio, p.avatar, p.created_at, p.badges
      from public.profiles p
     where p.id = p_id and (not public.site_locked() or public.is_staff());
$$;

-- Equipe da redação (selo do JB) e contas com algum selo de perfil: mesmos campos públicos.
create or replace function public.staff_profiles()
returns table (id uuid, name text, role text, bio text, avatar text, created_at timestamptz, badges text[])
language sql stable security definer set search_path = public
as $$
    select p.id, p.name, p.role, p.bio, p.avatar, p.created_at, p.badges
      from public.profiles p
     where (p.role in ('admin', 'coordenador', 'jornalista') or cardinality(p.badges) > 0)
       and (not public.site_locked() or public.is_staff())
     order by case p.role when 'admin' then 0 when 'coordenador' then 1 when 'jornalista' then 2 else 3 end, p.name;
$$;

-- Lista de contas para a aba Equipe do painel (só coordenador e admin). O e-mail serve para
-- identificar a pessoa certa; a foto fica de fora (a lista seria pesada).
create or replace function public.list_members(p_query text default '')
returns table (id uuid, name text, email text, role text, created_at timestamptz, badges text[])
language plpgsql stable security definer set search_path = public
as $$
declare q text := '%' || replace(replace(replace(coalesce(trim(p_query), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query
        select p.id, p.name, u.email::text, p.role, p.created_at, p.badges
          from public.profiles p
          join auth.users u on u.id = p.id
         where p.name ilike q or u.email ilike q
         order by case p.role when 'admin' then 0 when 'coordenador' then 1 when 'jornalista' then 2 else 3 end,
                  cardinality(p.badges) desc, p.name
         limit 200;
end;
$$;

-- Muda o cargo de alguém seguindo a hierarquia: admin coloca leitor/jornalista/coordenador;
-- coordenador só coloca/tira jornalista; ninguém muda o próprio; admin só pelo SQL Editor.
create or replace function public.set_member_role(p_id uuid, p_role text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
    me  text := public.my_role();
    cur text;
begin
    if auth.uid() is null or me is null or me not in ('admin', 'coordenador') then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_id = auth.uid() then
        raise exception 'não é possível alterar o próprio cargo' using errcode = '42501';
    end if;
    if p_role is null or p_role not in ('leitor', 'jornalista', 'coordenador') then
        raise exception 'cargo inválido' using errcode = '22023';
    end if;
    select role into cur from public.profiles where id = p_id for update;
    if cur is null then
        raise exception 'conta não encontrada' using errcode = 'P0002';
    end if;
    if cur = 'admin' then
        raise exception 'administradores só podem ser alterados pelo SQL Editor' using errcode = '42501';
    end if;
    if me = 'coordenador' and (cur not in ('leitor', 'jornalista') or p_role not in ('leitor', 'jornalista')) then
        raise exception 'coordenadores só colocam ou tiram jornalistas' using errcode = '42501';
    end if;
    if cur = p_role then
        return;
    end if;
    update public.profiles set role = p_role where id = p_id;
    insert into public.role_changes (target_id, target_name, old_role, new_role, changed_by, changed_by_name)
    select p_id, t.name, cur, p_role, auth.uid(), coalesce((select b.name from public.profiles b where b.id = auth.uid()), '')
      from public.profiles t where t.id = p_id;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
revoke execute on function public.news_set_creator() from public, anon, authenticated;
revoke all on function public.list_members(text) from public, anon;
revoke all on function public.set_member_role(uuid, text) from public, anon;
grant execute on function public.list_members(text) to authenticated;
grant execute on function public.set_member_role(uuid, text) to authenticated;
grant execute on function public.my_role(), public.is_staff(), public.is_editor() to anon, authenticated;
grant execute on function public.public_profile(uuid), public.staff_profiles() to anon, authenticated;
grant execute on function public.hit_news(uuid) to anon, authenticated;
-- Funções de trigger não devem ser chamáveis pela API (/rest/v1/rpc/...).
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.protect_profile_role() from public, anon, authenticated;
revoke execute on function public.comments_set_author() from public, anon, authenticated;
revoke execute on function public.comments_protect_update() from public, anon, authenticated;
revoke execute on function public.news_track_changes() from public, anon, authenticated;
revoke execute on function public.news_clear_updated() from public, anon, authenticated;

-- =====================================================================
-- Row Level Security: é AQUI que a segurança de verdade acontece.
-- A chave "anon" é pública; sem estas políticas qualquer pessoa editaria tudo.
-- =====================================================================
alter table public.profiles   enable row level security;
alter table public.news       enable row level security;
alter table public.comments   enable row level security;
alter table public.reports    enable row level security;
alter table public.newsletter enable row level security;
alter table public.news_views enable row level security;
alter table public.favorites  enable row level security;
alter table public.authors    enable row level security;
alter table public.news_versions enable row level security;
alter table public.role_changes enable row level security;

-- Nas políticas, auth.uid() e as funções de cargo ficam dentro de (select ...) para o Postgres
-- avaliá-los uma vez por consulta, e não linha a linha.

-- profiles: cada um lê/edita o próprio; admin lê todos. O cargo muda só pelo SQL Editor ou por
-- set_member_role; o perfil público (nome, foto, bio, cargo) sai pelas funções public_profile/staff_profiles.
create policy "profiles: ler o proprio ou admin" on public.profiles
    for select to authenticated using (id = (select auth.uid()) or (select public.is_admin()));
create policy "profiles: editar o proprio" on public.profiles
    for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- news: público lê só publicadas cuja data já chegou (data futura = agendada); a equipe lê todas.
-- Coordenador/admin fazem tudo; jornalista cria e edita só as próprias, e só até "aprovada".
create policy "news: ler publicadas ou equipe" on public.news
    for select to anon, authenticated using ((status = 'publicada' and date <= now()) or (select public.is_staff()));
create policy "news: equipe cria" on public.news
    for insert to authenticated with check (
        (select public.is_editor())
        or ((select public.my_role()) = 'jornalista' and created_by = (select auth.uid()) and status in ('rascunho', 'revisao', 'aprovada')));
-- (jornalista também edita as matérias em que é colaborador: news.editors)
create policy "news: equipe edita" on public.news
    for update to authenticated
    using (
        (select public.is_editor())
        or ((select public.my_role()) = 'jornalista'
            and (created_by = (select auth.uid()) or (select auth.uid()) = any (editors))
            and status in ('rascunho', 'revisao', 'aprovada')))
    with check (
        (select public.is_editor())
        or ((select public.my_role()) = 'jornalista'
            and (created_by = (select auth.uid()) or (select auth.uid()) = any (editors))
            and status in ('rascunho', 'revisao', 'aprovada')));
create policy "news: editor exclui" on public.news
    for delete to authenticated using ((select public.is_editor()));

-- comments: lê os de matérias publicadas; só quem tem conta comenta (em matéria publicada);
-- exclui o autor ou coordenador/admin.
create policy "comments: ler" on public.comments
    for select to anon, authenticated using (
        (select public.is_editor()) or exists (select 1 from public.news n where n.id = news_id and n.status = 'publicada' and n.date <= now()));
create policy "comments: criar" on public.comments
    for insert to authenticated with check (
        user_id = (select auth.uid())
        and exists (select 1 from public.news n where n.id = news_id and n.status = 'publicada' and n.date <= now()));
create policy "comments: excluir proprio ou editor" on public.comments
    for delete to authenticated using (user_id = (select auth.uid()) or (select public.is_editor()));
-- O autor (logado) edita o texto do próprio comentário em matéria publicada.
create policy "comments: autor edita" on public.comments
    for update to authenticated
    using (user_id = (select auth.uid())
           and exists (select 1 from public.news n where n.id = news_id and n.status = 'publicada' and n.date <= now()))
    with check (user_id = (select auth.uid()));

-- reports: quem tem conta (liberada) envia; só coordenador/admin lê/exclui.
create policy "reports: conta envia" on public.reports
    for insert to authenticated with check ((select public.account_ok()));
create policy "reports: editor le" on public.reports
    for select to authenticated using ((select public.is_editor()));
create policy "reports: editor exclui" on public.reports
    for delete to authenticated using ((select public.is_editor()));

-- newsletter: qualquer um assina; só coordenador/admin lê.
create policy "newsletter: assinar" on public.newsletter
    for insert to anon, authenticated with check (true);
create policy "newsletter: editor le" on public.newsletter
    for select to authenticated using ((select public.is_editor()));

-- news_views: leitura pública (escrita só via hit_news()).
create policy "views: ler" on public.news_views
    for select to anon, authenticated using (true);

-- favorites: só o dono.
create policy "favorites: dono" on public.favorites
    for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- authors: leitura pública; só coordenador/admin cadastra/edita/exclui.
create policy "authors: ler" on public.authors
    for select to anon, authenticated using (true);
create policy "authors: editor cria" on public.authors
    for insert to authenticated with check ((select public.is_editor()));
create policy "authors: editor edita" on public.authors
    for update to authenticated using ((select public.is_editor())) with check ((select public.is_editor()));
create policy "authors: editor exclui" on public.authors
    for delete to authenticated using ((select public.is_editor()));

-- news_versions: coordenador/admin; jornalista só das próprias matérias e das que colabora (quem grava é o gatilho news_track_changes).
create policy "versions: equipe le" on public.news_versions
    for select to authenticated using (
        (select public.is_editor())
        or ((select public.is_staff()) and exists (select 1 from public.news n where n.id = news_versions.news_id
                and (n.created_by = (select auth.uid()) or (select auth.uid()) = any (n.editors)))));
create policy "versions: editor exclui" on public.news_versions
    for delete to authenticated using ((select public.is_editor()));

-- role_changes: coordenador/admin leem; só set_member_role grava.
create policy "role_changes: editor le" on public.role_changes
    for select to authenticated using ((select public.is_editor()));

-- ---------- Privilégios mínimos (o RLS acima filtra as linhas) ----------
-- O Supabase concede ALL (inclusive TRUNCATE, que o RLS não filtra) por padrão: revogamos
-- e concedemos só o necessário. Inserções/atualizações ficam limitadas às colunas que o
-- cliente pode preencher; datas, papel (role) e contadores são definidos só pelo banco.
revoke all on public.profiles, public.news, public.comments, public.reports,
              public.newsletter, public.news_views, public.favorites,
              public.authors, public.news_versions, public.role_changes from anon, authenticated;
grant usage on schema public to anon, authenticated;
grant select                                                   on public.news       to anon, authenticated;
grant insert, update, delete                                   on public.news       to authenticated;
grant select                                                   on public.comments   to anon, authenticated;
grant insert (id, news_id, user_id, name, text)                on public.comments   to authenticated;
grant delete                                                   on public.comments   to authenticated;
grant update (text)                                            on public.comments   to authenticated;   -- só o texto
grant insert (id, subject, story, anonymous, name, email, attachment, attachments) on public.reports to authenticated;
grant select, delete                                           on public.reports    to authenticated;
grant insert (email)                                           on public.newsletter to anon, authenticated;
grant select                                                   on public.newsletter to authenticated;
grant select                                                   on public.news_views to anon, authenticated;
grant select                                                   on public.profiles   to authenticated;
grant update (name, bio, city, interests, avatar)              on public.profiles   to authenticated;
grant select, delete                                           on public.favorites  to authenticated;
grant insert (user_id, news_id)                                on public.favorites  to authenticated;
grant select                                                   on public.authors    to anon, authenticated;
grant insert (id, name, role, bio, avatar, columnist, official) on public.authors   to authenticated;
grant update (name, role, bio, avatar, columnist, official)    on public.authors    to authenticated;
grant delete                                                   on public.authors    to authenticated;
grant select, delete                                           on public.news_versions to authenticated;
grant select                                                   on public.role_changes to authenticated;

-- =====================================================================
-- Supabase Storage: imagens das notícias enviadas pelo painel.
-- Bucket público (leitura pela URL); enviar/trocar/apagar só administradores.
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('news-images', 'news-images', true, 2097152, array['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
on conflict (id) do nothing;

-- A equipe envia; trocar/apagar só coordenador/admin ou quem enviou o arquivo.
create policy "news-images: equipe lista" on storage.objects
    for select to authenticated using (bucket_id = 'news-images' and (select public.is_staff()));
create policy "news-images: equipe envia" on storage.objects
    for insert to authenticated with check (bucket_id = 'news-images' and (select public.is_staff()));
create policy "news-images: editor ou dono troca" on storage.objects
    for update to authenticated
    using (bucket_id = 'news-images' and ((select public.is_editor()) or ((select public.is_staff()) and owner_id = (select auth.uid())::text)))
    with check (bucket_id = 'news-images' and ((select public.is_editor()) or ((select public.is_staff()) and owner_id = (select auth.uid())::text)));
create policy "news-images: editor ou dono apaga" on storage.objects
    for delete to authenticated
    using (bucket_id = 'news-images' and ((select public.is_editor()) or ((select public.is_staff()) and owner_id = (select auth.uid())::text)));

-- =====================================================================
-- Central de Segurança: auditoria, idade mínima, limites contra spam e MFA da equipe
-- (igual a supabase/08_seguranca.sql; detalhes no cabeçalho daquele arquivo)
-- =====================================================================
-- ---------- 3. Auditoria ----------
create table if not exists public.audit_log (
    id           bigint generated always as identity primary key,
    at           timestamptz not null default now(),
    actor_id     uuid references public.profiles(id) on delete set null,
    actor_name   text not null default '',
    actor_role   text,
    action       text not null check (char_length(action) <= 60),
    target_type  text not null default '' check (char_length(target_type) <= 40),
    target_id    text not null default '' check (char_length(target_id) <= 80),
    target_label text not null default '' check (char_length(target_label) <= 300),
    details      jsonb not null default '{}'::jsonb check (jsonb_typeof(details) = 'object' and pg_column_size(details) <= 4000)
);
create index if not exists audit_log_at_idx on public.audit_log (at desc);
create index if not exists audit_log_actor_idx on public.audit_log (actor_id);
create index if not exists audit_log_action_idx on public.audit_log (action, at desc);
alter table public.audit_log enable row level security;

-- Grava um evento em nome de quem está logado (null = SQL Editor / sistema).
create or replace function public.audit(p_action text, p_type text, p_id text, p_label text, p_details jsonb default '{}'::jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
declare uid uuid := auth.uid(); n text; r text;
begin
    if uid is not null then select name, role into n, r from public.profiles where id = uid; end if;
    insert into public.audit_log (actor_id, actor_name, actor_role, action, target_type, target_id, target_label, details)
    values (case when n is null then null else uid end, coalesce(n, case when uid is null then 'Sistema / SQL Editor' else '' end), r,
            left(p_action, 60), left(coalesce(p_type, ''), 40), left(coalesce(p_id, ''), 80), left(coalesce(p_label, ''), 300), coalesce(p_details, '{}'::jsonb));
end;
$$;

-- Matérias: criação, mudança de status, edição de conteúdo e exclusão
create or replace function public.audit_news()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if tg_op = 'INSERT' then
        perform public.audit('news.create', 'news', new.id::text, new.title, jsonb_build_object('status', new.status, 'kind', new.kind));
    elsif tg_op = 'DELETE' then
        perform public.audit('news.delete', 'news', old.id::text, old.title, jsonb_build_object('status', old.status));
    else
        if new.status is distinct from old.status then
            perform public.audit('news.status', 'news', new.id::text, new.title, jsonb_build_object('from', old.status, 'to', new.status));
        end if;
        if (new.title, new.subtitle, new.body, new.image, new.author, new.category, new.kind, new.verdict, new.sources, new.timeline, new.people, new.chart, new.corrections, new.video, new.coauthors)
           is distinct from
           (old.title, old.subtitle, old.body, old.image, old.author, old.category, old.kind, old.verdict, old.sources, old.timeline, old.people, old.chart, old.corrections, old.video, old.coauthors) then
            perform public.audit('news.edit', 'news', new.id::text, new.title, '{}'::jsonb);
        end if;
        if new.editors is distinct from old.editors then
            perform public.audit('news.editors', 'news', new.id::text, new.title,
                jsonb_build_object('count', cardinality(new.editors),
                    'names', (select coalesce(jsonb_agg(p.name order by p.name), '[]'::jsonb) from public.profiles p where p.id = any (new.editors))));
        end if;
        if new.featured and not old.featured then
            perform public.audit('news.featured', 'news', new.id::text, new.title, '{}'::jsonb);
        end if;
    end if;
    return null;
end;
$$;
drop trigger if exists audit_news on public.news;
create trigger audit_news after insert or update or delete on public.news
    for each row execute function public.audit_news();

-- Comentário apagado por outra pessoa = moderação
create or replace function public.audit_comment_delete()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    -- (comentários apagados junto com a matéria não contam: a matéria já não existe)
    if auth.uid() is distinct from old.user_id and exists (select 1 from public.news where id = old.news_id) then
        perform public.audit('comment.moderate', 'comment', old.id::text, left(old.text, 120),
            jsonb_build_object('autor', old.name, 'news_id', old.news_id));
    end if;
    return null;
end;
$$;
drop trigger if exists audit_comment_delete on public.comments;
create trigger audit_comment_delete after delete on public.comments
    for each row execute function public.audit_comment_delete();

create or replace function public.audit_report_delete()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    perform public.audit('report.delete', 'report', old.id::text, old.subject, '{}'::jsonb);
    return null;
end;
$$;
drop trigger if exists audit_report_delete on public.reports;
create trigger audit_report_delete after delete on public.reports
    for each row execute function public.audit_report_delete();

create or replace function public.audit_authors()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if tg_op = 'INSERT' then perform public.audit('author.create', 'author', new.id::text, new.name, '{}'::jsonb);
    elsif tg_op = 'DELETE' then perform public.audit('author.delete', 'author', old.id::text, old.name, '{}'::jsonb);
    else perform public.audit('author.edit', 'author', new.id::text, new.name, '{}'::jsonb);
    end if;
    return null;
end;
$$;
drop trigger if exists audit_authors on public.authors;
create trigger audit_authors after insert or update or delete on public.authors
    for each row execute function public.audit_authors();

-- Toda mudança de cargo (pelo painel ou pelo SQL Editor)
create or replace function public.audit_profile_role()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if new.role is distinct from old.role then
        perform public.audit('role.change', 'profile', new.id::text, new.name, jsonb_build_object('from', old.role, 'to', new.role));
    end if;
    return null;
end;
$$;
drop trigger if exists audit_profile_role on public.profiles;
create trigger audit_profile_role after update of role on public.profiles
    for each row execute function public.audit_profile_role();

-- Eventos de conta informados pelo próprio site (login, MFA, senha). Só ações da lista, só
-- sobre a própria conta, no máximo 30 por 10 minutos.
create or replace function public.log_account_event(p_action text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
    if auth.uid() is null or p_action not in ('login', 'mfa.enabled', 'mfa.disabled', 'mfa.verified', 'password.changed') then
        raise exception 'evento inválido' using errcode = '22023';
    end if;
    if (select count(*) from public.audit_log where actor_id = auth.uid() and at > now() - interval '10 minutes') >= 30 then
        return;
    end if;
    perform public.audit('account.' || p_action, 'profile', auth.uid()::text, '', jsonb_build_object('aal', coalesce(auth.jwt() ->> 'aal', 'aal1')));
end;
$$;

-- Confirma a idade de quem ainda não confirmou (ex.: entrou pelo Google). Menor de 16: a conta
-- é apagada na hora (o JB não guarda dados de quem não tem a idade mínima).
create or replace function public.confirm_age(p_birth date)
returns text
language plpgsql security definer set search_path = public
as $$
begin
    if auth.uid() is null then
        raise exception 'não autenticado' using errcode = '42501';
    end if;
    if exists (select 1 from public.profiles where id = auth.uid() and age_verified_at is not null) then
        return 'ok';
    end if;
    if p_birth is null or p_birth < date '1900-01-01' or p_birth > current_date then
        raise exception 'data inválida' using errcode = '22023';
    end if;
    if p_birth > (current_date - make_interval(years => public.min_age()))::date then
        perform public.audit('account.underage_deleted', 'profile', auth.uid()::text, '', '{}'::jsonb);
        delete from auth.users where id = auth.uid();
        return 'underage';
    end if;
    update public.profiles set age_verified_at = now() where id = auth.uid();
    perform public.audit('account.age_confirmed', 'profile', auth.uid()::text, '', '{}'::jsonb);
    return 'ok';
end;
$$;

-- ---------- 6. Limites contra spam ----------
-- Contados no banco (o navegador não consegue burlar). Só valem para a API (anon/authenticated).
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
    elsif tg_table_name = 'newsletter' then
        select count(*) into n from public.newsletter where created_at > now() - interval '10 minutes';
        if n >= 150 then raise exception 'JB: muitas inscrições em pouco tempo; tente mais tarde' using errcode = '54000'; end if;
    end if;
    return new;
end;
$$;
create index if not exists comments_date_idx on public.comments (date desc);
drop trigger if exists throttle_comments on public.comments;
create trigger throttle_comments before insert on public.comments for each row execute function public.throttle_inserts();
drop trigger if exists throttle_reports on public.reports;
create trigger throttle_reports before insert on public.reports for each row execute function public.throttle_inserts();
drop trigger if exists throttle_newsletter on public.newsletter;
create trigger throttle_newsletter before insert on public.newsletter for each row execute function public.throttle_inserts();

-- ---------- 7. Resumo para a aba "Segurança" (coordenador e admin) ----------
create or replace function public.security_overview()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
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
                order by case p.role when 'admin' then 0 when 'coordenador' then 1 else 2 end, p.name)
            from public.profiles p join auth.users u on u.id = p.id
            where p.role in ('admin', 'coordenador', 'jornalista')), '[]'::jsonb),
        'audit_24h', (select count(*) from public.audit_log where at > now() - interval '24 hours'));
end;
$$;

-- ---------- 8. Políticas ----------
-- Conta não liberada (idade não confirmada, ou MFA pendente) não grava nada em nome próprio.
drop policy if exists "profiles: conta liberada edita" on public.profiles;
create policy "profiles: conta liberada edita" on public.profiles
    as restrictive for update to authenticated using ((select public.account_ok())) with check ((select public.account_ok()));
drop policy if exists "favorites: conta liberada grava" on public.favorites;
create policy "favorites: conta liberada grava" on public.favorites
    as restrictive for insert to authenticated with check ((select public.account_ok()));
drop policy if exists "favorites: conta liberada apaga" on public.favorites;
create policy "favorites: conta liberada apaga" on public.favorites
    as restrictive for delete to authenticated using ((select public.account_ok()));
drop policy if exists "comments: conta liberada comenta" on public.comments;
create policy "comments: conta liberada comenta" on public.comments
    as restrictive for insert to authenticated with check ((select public.account_ok()));
drop policy if exists "comments: conta liberada apaga" on public.comments;
create policy "comments: conta liberada apaga" on public.comments
    as restrictive for delete to authenticated using ((select public.account_ok()));
drop policy if exists "comments: conta liberada edita" on public.comments;
create policy "comments: conta liberada edita" on public.comments
    as restrictive for update to authenticated using ((select public.account_ok())) with check ((select public.account_ok()));

drop policy if exists "audit: editor le" on public.audit_log;
create policy "audit: editor le" on public.audit_log
    for select to authenticated using ((select public.is_editor()));

-- ---------- 9. Privilégios ----------
revoke all on public.audit_log from anon, authenticated;
grant select on public.audit_log to authenticated;
-- age_verified_at só muda por confirm_age (o update da API é por coluna e não a inclui)
revoke update on public.profiles from authenticated;
grant update (name, bio, city, interests, avatar) on public.profiles to authenticated;

revoke all on function public.audit(text, text, text, text, jsonb) from public, anon, authenticated;
revoke all on function public.audit_news() from public, anon, authenticated;
revoke all on function public.audit_comment_delete() from public, anon, authenticated;
revoke all on function public.audit_report_delete() from public, anon, authenticated;
revoke all on function public.audit_authors() from public, anon, authenticated;
revoke all on function public.audit_profile_role() from public, anon, authenticated;
revoke all on function public.check_signup_age() from public, anon, authenticated;
revoke all on function public.throttle_inserts() from public, anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.log_account_event(text) from public, anon;
revoke all on function public.confirm_age(date) from public, anon;
revoke all on function public.security_overview() from public, anon;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.log_account_event(text) to authenticated;
grant execute on function public.confirm_age(date) to authenticated;
grant execute on function public.security_overview() to authenticated;
grant execute on function public.delete_my_account() to authenticated;
grant execute on function public.min_age(), public.account_ok() to anon, authenticated;
grant execute on function public.my_role(), public.is_staff(), public.is_editor(), public.is_admin() to anon, authenticated;

-- =====================================================================
-- Selos de perfil, modo lockdown e anexos das denúncias
-- (igual a supabase/10_equipe_selos_lockdown.sql; detalhes no cabeçalho daquele arquivo)
-- =====================================================================
-- ---------- Selos: Colaborador, Apoiador Oficial, Ajudante do Jornal, Repórter ----------
-- Coordenador: só em leitores e jornalistas. Admin: em qualquer conta, menos administradores.
create or replace function public.set_member_badges(p_id uuid, p_badges text[])
returns void
language plpgsql security definer set search_path = public
as $$
declare
    me  text := public.my_role();
    cur text;
    nb  text[];
begin
    if auth.uid() is null or me is null or me not in ('admin', 'coordenador') then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_id = auth.uid() then
        raise exception 'não é possível alterar os próprios selos' using errcode = '42501';
    end if;
    select coalesce(array_agg(distinct b order by b), '{}') into nb
      from unnest(coalesce(p_badges, '{}')) b where b is not null;
    if not (nb <@ array['colaborador', 'apoiador', 'ajudante', 'reporter']::text[]) then
        raise exception 'selo inválido' using errcode = '22023';
    end if;
    select role into cur from public.profiles where id = p_id for update;
    if cur is null then
        raise exception 'conta não encontrada' using errcode = 'P0002';
    end if;
    if cur = 'admin' then
        raise exception 'administradores só podem ser alterados pelo SQL Editor' using errcode = '42501';
    end if;
    if me = 'coordenador' and cur not in ('leitor', 'jornalista') then
        raise exception 'coordenadores só dão selos a leitores e jornalistas' using errcode = '42501';
    end if;
    update public.profiles set badges = nb where id = p_id;
end;
$$;

create or replace function public.audit_profile_badges()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if new.badges is distinct from old.badges then
        perform public.audit('badge.change', 'profile', new.id::text, new.name, jsonb_build_object('from', old.badges, 'to', new.badges));
    end if;
    return null;
end;
$$;
drop trigger if exists audit_profile_badges on public.profiles;
create trigger audit_profile_badges after update of badges on public.profiles
    for each row execute function public.audit_profile_badges();

-- ---------- Modo lockdown ----------
alter table public.site_settings enable row level security;
revoke all on public.site_settings from anon, authenticated;   -- só pelas funções abaixo

create or replace function public.site_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
    select jsonb_build_object('lockdown', s.lockdown, 'message', case when s.lockdown then s.lockdown_message else '' end,
                              'since', case when s.lockdown then s.changed_at end)
      from public.site_settings s where s.id = 1;
$$;

create or replace function public.set_lockdown(p_on boolean, p_message text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare msg text := left(coalesce(trim(p_message), ''), 500);
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    update public.site_settings
       set lockdown = coalesce(p_on, false), lockdown_message = msg, changed_at = now(),
           changed_by_name = coalesce((select p.name from public.profiles p where p.id = auth.uid()), '')
     where id = 1;
    perform public.audit(case when coalesce(p_on, false) then 'site.lockdown_on' else 'site.lockdown_off' end,
                         'site', '1', 'Modo lockdown', jsonb_build_object('message', left(msg, 200)));
end;
$$;

-- Políticas RESTRITIVAS: valem junto com as outras. Com o site aberto não mudam nada; fechado,
-- só a equipe (conta liberada) lê ou grava. Cadastros novos e leituras também param
-- (check_signup_age e hit_news).
create policy "lockdown: news" on public.news
    as restrictive for select to anon, authenticated using (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: comments" on public.comments
    as restrictive for all to anon, authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: reports" on public.reports
    as restrictive for all to anon, authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: newsletter" on public.newsletter
    as restrictive for all to anon, authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: favorites" on public.favorites
    as restrictive for all to authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: authors" on public.authors
    as restrictive for all to anon, authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: views" on public.news_views
    as restrictive for select to anon, authenticated using (not (select public.site_locked()) or (select public.is_staff()));
create policy "lockdown: profiles" on public.profiles
    as restrictive for update to authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));

-- ---------- Anexos das denúncias: bucket PRIVADO (só coordenador/admin abrem, por link temporário) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('report-files', 'report-files', false, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- Envio: conta liberada, site aberto (ou equipe) e no máximo 20 arquivos por conta a cada 10 minutos
create or replace function public.report_upload_ok()
returns boolean
language sql stable security definer set search_path = public
as $$
    select public.account_ok()
       and (not public.site_locked() or public.is_staff())
       and (select count(*) from storage.objects o
             where o.bucket_id = 'report-files' and o.owner_id = (select auth.uid())::text
               and o.created_at > now() - interval '10 minutes') < 20;
$$;
create policy "report-files: conta envia" on storage.objects
    for insert to authenticated with check (bucket_id = 'report-files' and (select public.report_upload_ok()));
create policy "report-files: editor le" on storage.objects
    for select to authenticated using (bucket_id = 'report-files' and (select public.is_editor()));
create policy "report-files: editor apaga" on storage.objects
    for delete to authenticated using (bucket_id = 'report-files' and (select public.is_editor()));

-- ---------- Privilégios ----------
revoke all on function public.site_locked() from public;
revoke all on function public.site_status() from public;
revoke all on function public.set_lockdown(boolean, text) from public, anon;
revoke all on function public.set_member_badges(uuid, text[]) from public, anon;
revoke all on function public.audit_profile_badges() from public, anon, authenticated;
revoke all on function public.news_set_editors() from public, anon, authenticated;
revoke all on function public.report_upload_ok() from public, anon;
grant execute on function public.site_locked(), public.site_status() to anon, authenticated;
grant execute on function public.set_lockdown(boolean, text), public.set_member_badges(uuid, text[]) to authenticated;
grant execute on function public.report_upload_ok() to authenticated;
grant execute on function public.report_attachments_ok(jsonb) to anon, authenticated;

-- =====================================================================
-- Divisões (JB Educa e Professor), créditos de edição, selos e tags, seguir matérias,
-- notificações (sino e push) e visitas do site
-- (igual a supabase/11_divisoes_tags_notificacoes.sql; detalhes no cabeçalho daquele arquivo)
-- =====================================================================

create extension if not exists pg_net with schema extensions;

-- ---------- 1. Divisões ----------
create table if not exists public.divisions (
    slug        text primary key check (slug ~ '^[a-z][a-z0-9-]{1,30}$'),
    name        text not null check (char_length(name) between 1 and 60),
    description text not null default '' check (char_length(description) <= 300),
    sort        int  not null default 0
);
insert into public.divisions (slug, name, description, sort) values
    ('jb', 'Jornal Brasileiro', 'Notícias, reportagens, análises e checagens.', 0),
    ('educa', 'JB Educa', 'Aulas, explicações e exercícios para estudantes.', 1)
on conflict (slug) do nothing;
alter table public.divisions enable row level security;
revoke all on public.divisions from anon, authenticated;
grant select on public.divisions to anon, authenticated;
drop policy if exists "divisions: ler" on public.divisions;
create policy "divisions: ler" on public.divisions for select to anon, authenticated using (true);

alter table public.news add column if not exists division text not null default 'jb';
alter table public.news drop constraint if exists news_division_fkey;
alter table public.news add constraint news_division_fkey foreign key (division) references public.divisions (slug) on update cascade;
create index if not exists news_division_idx on public.news (division);

-- Disciplinas do JB Educa entram como editorias; tipos novos: aula e lista de exercícios
alter table public.news drop constraint if exists news_category_check;
alter table public.news add constraint news_category_check check (category in (
    'politica', 'economia', 'esportes', 'investigacao', 'tecnologia', 'infraestrutura', 'brasil', 'mundo', 'educacao', 'saude', 'meioambiente', 'cultura',
    'matematica', 'portugues', 'ciencias', 'historia', 'geografia', 'ingles', 'redacao'));
alter table public.news drop constraint if exists news_kind_check;
alter table public.news add constraint news_kind_check check (kind in (
    'noticia', 'reportagem', 'analise', 'opiniao', 'editorial', 'entrevista', 'checagem', 'aovivo', 'aula', 'exercicios'));

-- ---------- 2. Cargo professor ----------
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'coordenador', 'jornalista', 'professor', 'leitor'));

create or replace function public.is_staff()
returns boolean
language sql stable security definer set search_path = public
as $$ select coalesce(public.my_role() in ('admin', 'coordenador', 'jornalista', 'professor'), false) $$;

-- Jornalista: qualquer divisão. Professor: só o JB Educa. Os dois param em "Aprovada".
drop policy if exists "news: equipe cria" on public.news;
create policy "news: equipe cria" on public.news
    for insert to authenticated with check (
        (select public.is_editor())
        or ((select public.my_role()) = 'jornalista' and created_by = (select auth.uid())
            and status in ('rascunho', 'revisao', 'aprovada'))
        or ((select public.my_role()) = 'professor' and created_by = (select auth.uid())
            and status in ('rascunho', 'revisao', 'aprovada') and division = 'educa'));

drop policy if exists "news: equipe edita" on public.news;
create policy "news: equipe edita" on public.news
    for update to authenticated
    using (
        (select public.is_editor())
        or ((select public.my_role()) = 'jornalista'
            and (created_by = (select auth.uid()) or (select auth.uid()) = any (editors))
            and status in ('rascunho', 'revisao', 'aprovada'))
        or ((select public.my_role()) = 'professor'
            and (created_by = (select auth.uid()) or (select auth.uid()) = any (editors))
            and status in ('rascunho', 'revisao', 'aprovada') and division = 'educa'))
    with check (
        (select public.is_editor())
        or ((select public.my_role()) = 'jornalista'
            and (created_by = (select auth.uid()) or (select auth.uid()) = any (editors))
            and status in ('rascunho', 'revisao', 'aprovada'))
        or ((select public.my_role()) = 'professor'
            and (created_by = (select auth.uid()) or (select auth.uid()) = any (editors))
            and status in ('rascunho', 'revisao', 'aprovada') and division = 'educa'));

-- ---------- 5a. Notificações (antes das funções de cargo, que avisam os administradores) ----------
create table if not exists public.notifications (
    id         bigint generated always as identity primary key,
    user_id    uuid not null references auth.users (id) on delete cascade,
    kind       text not null check (kind in ('follow', 'live', 'security')),
    title      text not null check (char_length(title) <= 200),
    body       text not null default '' check (char_length(body) <= 500),
    url        text not null default '' check (url ~ '^(pages/[a-z0-9-]+\.html(\?[A-Za-z0-9=&%._-]{0,200})?)?$'),
    news_id    uuid references public.news (id) on delete cascade,
    created_at timestamptz not null default now(),
    read_at    timestamptz
);
create index if not exists notifications_user_idx on public.notifications (user_id, created_at desc);
create index if not exists notifications_news_idx on public.notifications (news_id);
alter table public.notifications enable row level security;
revoke all on public.notifications from anon, authenticated;
grant select, delete on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;
drop policy if exists "notifications: dono le" on public.notifications;
create policy "notifications: dono le" on public.notifications for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "notifications: dono marca" on public.notifications;
create policy "notifications: dono marca" on public.notifications for update to authenticated
    using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
drop policy if exists "notifications: dono apaga" on public.notifications;
create policy "notifications: dono apaga" on public.notifications for delete to authenticated using (user_id = (select auth.uid()));

-- Aparelhos inscritos para receber push. Só serviços de push conhecidos (o site manda os avisos
-- para estes endereços). Gravado só pelas funções push_subscribe/push_unsubscribe.
create table if not exists public.push_subscriptions (
    endpoint   text primary key check (char_length(endpoint) <= 1000 and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|[a-z0-9.-]+\.notify\.windows\.com|web\.push\.apple\.com|[a-z0-9.-]+\.push\.apple\.com)/'),
    user_id    uuid not null references auth.users (id) on delete cascade,
    p256dh     text not null check (p256dh ~ '^[A-Za-z0-9_-]{80,100}={0,2}$'),
    auth       text not null check (auth ~ '^[A-Za-z0-9_-]{16,30}={0,2}$'),
    created_at timestamptz not null default now()
);
create index if not exists push_subscriptions_user_idx on public.push_subscriptions (user_id);
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from anon, authenticated;
grant select (endpoint, created_at) on public.push_subscriptions to authenticated;
drop policy if exists "push: dono le" on public.push_subscriptions;
create policy "push: dono le" on public.push_subscriptions for select to authenticated using (user_id = (select auth.uid()));

-- Envia o push (assíncrono, pelo pg_net) para a Function /api/push do site, que criptografa e
-- entrega a cada aparelho. Sem pg_net ou sem os segredos no Vault, não faz nada.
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
    select s.decrypted_secret into hook from vault.decrypted_secrets s where s.name = 'jb_push_hook_url';
    select s.decrypted_secret into secret from vault.decrypted_secrets s where s.name = 'jb_push_hook_secret';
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

-- Cria (ou agrupa) a notificação de cada conta e manda o push. Mesma matéria e mesmo tipo, ainda
-- não lida, nos últimos 15 minutos: atualiza a existente em vez de empilhar outra. 100 por conta.
create or replace function public.notify_users(p_users uuid[], p_kind text, p_title text, p_body text, p_url text, p_news uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare users uuid[];
begin
    select coalesce(array_agg(distinct u), '{}') into users from unnest(p_users) u where u is not null;
    if cardinality(users) = 0 then
        return;
    end if;
    if p_news is not null then
        update public.notifications n
           set title = left(p_title, 200), body = left(coalesce(p_body, ''), 500), created_at = now()
         where n.user_id = any (users) and n.news_id = p_news and n.kind = p_kind and n.read_at is null
           and n.created_at > now() - interval '15 minutes';
    end if;
    insert into public.notifications (user_id, kind, title, body, url, news_id)
    select u, p_kind, left(p_title, 200), left(coalesce(p_body, ''), 500), coalesce(p_url, ''), p_news
      from unnest(users) u
     where p_news is null
        or not exists (select 1 from public.notifications n where n.user_id = u and n.news_id = p_news and n.kind = p_kind
                          and n.read_at is null and n.created_at > now() - interval '15 minutes');
    delete from public.notifications d
     where d.id in (select z.id from (select n.id, row_number() over (partition by n.user_id order by n.created_at desc, n.id desc) rn
                                        from public.notifications n where n.user_id = any (users)) z
                     where z.rn > 100);
    perform public.push_dispatch(users, p_title, p_body, p_url, p_kind || '-' || coalesce(p_news::text, 'jb'));
end;
$$;

-- Administradores (menos quem fez a ação) recebem os avisos de segurança
create or replace function public.notify_admins(p_title text, p_body text, p_url text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
    perform public.notify_users((select array_agg(p.id) from public.profiles p where p.role = 'admin' and p.id is distinct from auth.uid()),
                                'security', p_title, p_body, p_url, null);
end;
$$;

-- ---------- 2b. Cargos e selos com o professor ----------
create or replace function public.set_member_role(p_id uuid, p_role text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
    me  text := public.my_role();
    cur text;
    who text;
    tgt text;
begin
    if auth.uid() is null or me is null or me not in ('admin', 'coordenador') then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_id = auth.uid() then
        raise exception 'não é possível alterar o próprio cargo' using errcode = '42501';
    end if;
    if p_role is null or p_role not in ('leitor', 'jornalista', 'professor', 'coordenador') then
        raise exception 'cargo inválido' using errcode = '22023';
    end if;
    select role, name into cur, tgt from public.profiles where id = p_id for update;
    if cur is null then
        raise exception 'conta não encontrada' using errcode = 'P0002';
    end if;
    if cur = 'admin' then
        raise exception 'administradores só podem ser alterados pelo SQL Editor' using errcode = '42501';
    end if;
    if me = 'coordenador' and (cur not in ('leitor', 'jornalista', 'professor') or p_role not in ('leitor', 'jornalista', 'professor')) then
        raise exception 'coordenadores só colocam ou tiram jornalistas e professores' using errcode = '42501';
    end if;
    if cur = p_role then
        return;
    end if;
    update public.profiles set role = p_role where id = p_id;
    who := coalesce((select b.name from public.profiles b where b.id = auth.uid()), '');
    insert into public.role_changes (target_id, target_name, old_role, new_role, changed_by, changed_by_name)
    values (p_id, tgt, cur, p_role, auth.uid(), who);
    -- Coordenação muda: aviso de segurança para os administradores
    if cur = 'coordenador' or p_role = 'coordenador' then
        perform public.notify_admins('Mudança na coordenação',
            left(tgt, 80) || ': ' || cur || ' → ' || p_role || ' (por ' || left(who, 80) || ')', 'pages/admin-equipe.html');
    end if;
end;
$$;

-- ---------- 4. Catálogo de selos e tags ----------
create table if not exists public.badges (
    slug         text primary key check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 30),
    label        text not null check (char_length(trim(label)) between 1 and 40),
    description  text not null default '' check (char_length(description) <= 200),
    color        text not null default 'accent' check (color in ('accent', 'blue', 'green', 'orange', 'purple', 'gray')),
    for_profiles boolean not null default true,
    for_news     boolean not null default false,
    active       boolean not null default true,
    sort         int not null default 0,
    created_at   timestamptz not null default now()
);
insert into public.badges (slug, label, description, color, for_profiles, for_news, sort) values
    ('colaborador', 'Colaborador', 'Colabora com conteúdo, informações ou pautas para o JB.', 'accent', true, false, 1),
    ('apoiador', 'Apoiador Oficial', 'Apoia oficialmente o projeto do Jornal Brasileiro.', 'accent', true, false, 2),
    ('ajudante', 'Ajudante do Jornal', 'Ajuda a redação no dia a dia do jornal.', 'accent', true, false, 3),
    ('reporter', 'Repórter', 'Repórter que contribui com o JB.', 'accent', true, false, 4),
    ('exclusivo', 'Exclusivo', 'Informação apurada e publicada primeiro pelo JB.', 'accent', false, true, 10),
    ('especial', 'Especial', 'Reportagem especial, com apuração aprofundada.', 'purple', false, true, 11),
    ('dados-abertos', 'Dados abertos', 'Matéria construída a partir de dados públicos, com as fontes indicadas.', 'blue', false, true, 12)
on conflict (slug) do nothing;
alter table public.badges enable row level security;
revoke all on public.badges from anon, authenticated;
grant select on public.badges to anon, authenticated;
grant insert (slug, label, description, color, for_profiles, for_news, active, sort) on public.badges to authenticated;
grant update (label, description, color, for_profiles, for_news, active, sort) on public.badges to authenticated;
grant delete on public.badges to authenticated;
drop policy if exists "badges: ler" on public.badges;
create policy "badges: ler" on public.badges for select to anon, authenticated using (true);
drop policy if exists "badges: editor cria" on public.badges;
create policy "badges: editor cria" on public.badges for insert to authenticated with check ((select public.is_editor()));
drop policy if exists "badges: editor edita" on public.badges;
create policy "badges: editor edita" on public.badges for update to authenticated using ((select public.is_editor())) with check ((select public.is_editor()));
drop policy if exists "badges: editor exclui" on public.badges;
create policy "badges: editor exclui" on public.badges for delete to authenticated using ((select public.is_editor()));

create table if not exists public.tags (
    slug        text primary key check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 60),
    name        text not null check (char_length(trim(name)) between 1 and 60),
    description text not null default '' check (char_length(description) <= 300),
    created_at  timestamptz not null default now()
);
alter table public.tags enable row level security;
revoke all on public.tags from anon, authenticated;
grant select on public.tags to anon, authenticated;
grant insert (slug, name, description) on public.tags to authenticated;
grant update (name, description) on public.tags to authenticated;
grant delete on public.tags to authenticated;
drop policy if exists "tags: ler" on public.tags;
create policy "tags: ler" on public.tags for select to anon, authenticated using (true);
-- Qualquer pessoa da equipe cria uma tag ao escrever; editar e excluir é da coordenação
drop policy if exists "tags: equipe cria" on public.tags;
create policy "tags: equipe cria" on public.tags for insert to authenticated with check ((select public.is_staff()));
drop policy if exists "tags: editor edita" on public.tags;
create policy "tags: editor edita" on public.tags for update to authenticated using ((select public.is_editor())) with check ((select public.is_editor()));
drop policy if exists "tags: editor exclui" on public.tags;
create policy "tags: editor exclui" on public.tags for delete to authenticated using ((select public.is_editor()));

-- Selos de perfil passam a vir do catálogo (antes: lista fixa)
alter table public.profiles drop constraint if exists profiles_badges_check;
alter table public.profiles add constraint profiles_badges_check check (cardinality(badges) <= 8 and array_position(badges, null) is null);

create or replace function public.set_member_badges(p_id uuid, p_badges text[])
returns void
language plpgsql security definer set search_path = public
as $$
declare
    me  text := public.my_role();
    cur text;
    nb  text[];
begin
    if auth.uid() is null or me is null or me not in ('admin', 'coordenador') then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if p_id = auth.uid() then
        raise exception 'não é possível alterar os próprios selos' using errcode = '42501';
    end if;
    select coalesce(array_agg(distinct b order by b), '{}') into nb
      from unnest(coalesce(p_badges, '{}')) b where b is not null;
    if exists (select 1 from unnest(nb) b where not exists (select 1 from public.badges g where g.slug = b and g.for_profiles and g.active))
       or cardinality(nb) > 8 then
        raise exception 'selo inválido' using errcode = '22023';
    end if;
    select role into cur from public.profiles where id = p_id for update;
    if cur is null then
        raise exception 'conta não encontrada' using errcode = 'P0002';
    end if;
    if cur = 'admin' then
        raise exception 'administradores só podem ser alterados pelo SQL Editor' using errcode = '42501';
    end if;
    if me = 'coordenador' and cur not in ('leitor', 'jornalista', 'professor') then
        raise exception 'coordenadores só dão selos a leitores, jornalistas e professores' using errcode = '42501';
    end if;
    update public.profiles set badges = nb where id = p_id;
end;
$$;

-- ---------- 3. Créditos, tags e selos nas matérias ----------
alter table public.news add column if not exists edit_credits text[] not null default '{}';
alter table public.news add column if not exists tags text[] not null default '{}';
alter table public.news add column if not exists badges text[] not null default '{}';
alter table public.news drop constraint if exists news_edit_credits_check;
alter table public.news add constraint news_edit_credits_check
    check (cardinality(edit_credits) <= 10 and array_position(edit_credits, null) is null and char_length(array_to_string(edit_credits, '')) <= 1200);
alter table public.news drop constraint if exists news_tags_check;
alter table public.news add constraint news_tags_check check (cardinality(tags) <= 10 and array_position(tags, null) is null);
alter table public.news drop constraint if exists news_badges_check;
alter table public.news add constraint news_badges_check check (cardinality(badges) <= 3 and array_position(badges, null) is null);
create index if not exists news_tags_idx on public.news using gin (tags);
grant insert (division, edit_credits, tags, badges) on public.news to authenticated;
grant update (division, edit_credits, tags, badges) on public.news to authenticated;

-- Tags e selos inexistentes (ou selo que não vale para matérias) são descartados ao salvar
create or replace function public.news_clean_labels()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if tg_op = 'INSERT' or new.tags is distinct from old.tags then
        new.tags := coalesce((select array_agg(z.t order by z.o) from (select u.t, min(u.o) o from unnest(new.tags) with ordinality u(t, o)
                                where exists (select 1 from public.tags g where g.slug = u.t) group by u.t) z), '{}');
    end if;
    if tg_op = 'INSERT' or new.badges is distinct from old.badges then
        new.badges := coalesce((select array_agg(z.t order by z.o) from (select u.t, min(u.o) o from unnest(new.badges) with ordinality u(t, o)
                                  where exists (select 1 from public.badges g where g.slug = u.t and g.for_news and g.active) group by u.t) z), '{}');
    end if;
    return new;
end;
$$;
drop trigger if exists news_clean_labels on public.news;
create trigger news_clean_labels before insert or update on public.news
    for each row execute function public.news_clean_labels();

-- Tag ou selo excluído sai das matérias e dos perfis
create or replace function public.labels_cleanup()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if tg_table_name = 'tags' then
        update public.news set tags = array_remove(tags, old.slug) where old.slug = any (tags);
    else
        update public.news set badges = array_remove(badges, old.slug) where old.slug = any (badges);
        update public.profiles set badges = array_remove(badges, old.slug) where old.slug = any (badges);
    end if;
    return null;
end;
$$;
drop trigger if exists tags_cleanup on public.tags;
create trigger tags_cleanup after delete on public.tags for each row execute function public.labels_cleanup();
drop trigger if exists badges_cleanup on public.badges;
create trigger badges_cleanup after delete on public.badges for each row execute function public.labels_cleanup();

-- Catálogo de selos e tags na auditoria
create or replace function public.audit_labels()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare r jsonb := coalesce(to_jsonb(new), to_jsonb(old));
begin
    perform public.audit((case when tg_table_name = 'tags' then 'tag.' else 'badge.' end) ||
                         (case tg_op when 'INSERT' then 'create' when 'UPDATE' then 'edit' else 'delete' end),
                         tg_table_name, r ->> 'slug', coalesce(r ->> 'name', r ->> 'label', ''), '{}'::jsonb);
    return null;
end;
$$;
drop trigger if exists audit_tags on public.tags;
create trigger audit_tags after insert or update or delete on public.tags for each row execute function public.audit_labels();
drop trigger if exists audit_badges on public.badges;
create trigger audit_badges after insert or update or delete on public.badges for each row execute function public.audit_labels();

-- Créditos de edição entram no histórico de versões
create or replace function public.news_track_changes()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if (new.title, new.subtitle, new.body, new.image, new.author, new.category, new.kind, new.verdict,
        new.sources, new.timeline, new.people, new.chart, new.video, new.coauthors, new.edit_credits)
       is distinct from
       (old.title, old.subtitle, old.body, old.image, old.author, old.category, old.kind, old.verdict,
        old.sources, old.timeline, old.people, old.chart, old.video, old.coauthors, old.edit_credits) then
        insert into public.news_versions (news_id, replaced_by, snapshot)
        values (old.id,
                coalesce((select left(p.name, 120) from public.profiles p where p.id = auth.uid()), ''),
                jsonb_build_object('title', old.title, 'subtitle', old.subtitle, 'body', old.body, 'image', old.image,
                                   'author', old.author, 'category', old.category, 'kind', old.kind, 'verdict', old.verdict,
                                   'sources', old.sources, 'timeline', old.timeline, 'people', old.people, 'chart', old.chart,
                                   'video', old.video, 'coauthors', to_jsonb(old.coauthors), 'edit_credits', to_jsonb(old.edit_credits)));
        delete from public.news_versions
         where news_id = old.id
           and id not in (select id from public.news_versions where news_id = old.id order by replaced_at desc, id desc limit 20);
        new.updated_at := now();
    elsif (new.updates, new.corrections) is distinct from (old.updates, old.corrections) then
        new.updated_at := now();
    else
        new.updated_at := old.updated_at;
    end if;
    return new;
end;
$$;

create or replace function public.audit_news()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if tg_op = 'INSERT' then
        perform public.audit('news.create', 'news', new.id::text, new.title, jsonb_build_object('status', new.status, 'kind', new.kind, 'division', new.division));
    elsif tg_op = 'DELETE' then
        perform public.audit('news.delete', 'news', old.id::text, old.title, jsonb_build_object('status', old.status));
    else
        if new.status is distinct from old.status then
            perform public.audit('news.status', 'news', new.id::text, new.title, jsonb_build_object('from', old.status, 'to', new.status));
        end if;
        if (new.title, new.subtitle, new.body, new.image, new.author, new.category, new.kind, new.verdict, new.sources, new.timeline, new.people,
            new.chart, new.corrections, new.video, new.coauthors, new.edit_credits, new.division)
           is distinct from
           (old.title, old.subtitle, old.body, old.image, old.author, old.category, old.kind, old.verdict, old.sources, old.timeline, old.people,
            old.chart, old.corrections, old.video, old.coauthors, old.edit_credits, old.division) then
            perform public.audit('news.edit', 'news', new.id::text, new.title, '{}'::jsonb);
        end if;
        if new.editors is distinct from old.editors then
            perform public.audit('news.editors', 'news', new.id::text, new.title,
                jsonb_build_object('count', cardinality(new.editors),
                    'names', (select coalesce(jsonb_agg(p.name order by p.name), '[]'::jsonb) from public.profiles p where p.id = any (new.editors))));
        end if;
        if new.featured and not old.featured then
            perform public.audit('news.featured', 'news', new.id::text, new.title, '{}'::jsonb);
        end if;
    end if;
    return null;
end;
$$;

-- ---------- 5b. Seguir matérias e avisos de atualização ----------
create table if not exists public.follows (
    user_id    uuid not null references auth.users (id) on delete cascade,
    news_id    uuid not null references public.news (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (user_id, news_id)
);
create index if not exists follows_news_idx on public.follows (news_id);
alter table public.follows enable row level security;
revoke all on public.follows from anon, authenticated;
grant select, delete on public.follows to authenticated;
grant insert (user_id, news_id) on public.follows to authenticated;
drop policy if exists "follows: dono" on public.follows;
create policy "follows: dono" on public.follows for all to authenticated
    using (user_id = (select auth.uid()))
    with check (user_id = (select auth.uid()) and exists (select 1 from public.news n where n.id = news_id));
-- Até 500 matérias seguidas por conta (num gatilho: contar na política faria a política ler a própria tabela)
create or replace function public.follows_limit()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
    if (select count(*) from public.follows f where f.user_id = new.user_id) >= 500 then
        raise exception 'limite de matérias seguidas' using errcode = '54000';
    end if;
    return new;
end;
$$;
drop trigger if exists follows_limit on public.follows;
create trigger follows_limit before insert on public.follows for each row execute function public.follows_limit();
drop policy if exists "follows: conta liberada grava" on public.follows;
create policy "follows: conta liberada grava" on public.follows as restrictive for insert to authenticated with check ((select public.account_ok()));
drop policy if exists "lockdown: follows" on public.follows;
create policy "lockdown: follows" on public.follows as restrictive for all to authenticated
    using (not (select public.site_locked()) or (select public.is_staff()))
    with check (not (select public.site_locked()) or (select public.is_staff()));

-- Avisar de TODAS as coberturas ao vivo (opção na Minha Central)
alter table public.profiles add column if not exists notify_live boolean not null default false;
grant update (notify_live) on public.profiles to authenticated;

-- Matéria publicada mudou: avisa quem segue (e, no ao vivo, quem pediu todas as coberturas)
create or replace function public.news_notify()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
    users uuid[];
    k     text;
    t     text;
    b     text;
    up    jsonb;
begin
    if new.status <> 'publicada' or new.date > now() or old.status <> 'publicada' or old.date > now() or public.site_locked() then
        return null;
    end if;
    if jsonb_array_length(new.updates) > jsonb_array_length(old.updates) then
        select u into up from jsonb_array_elements(new.updates) u order by u ->> 'date' desc nulls last limit 1;
        k := 'live';
        t := 'Ao vivo: ' || left(new.title, 180);
        b := left(coalesce(up ->> 'text', 'Nova atualização na cobertura.'), 300);
        select array_agg(distinct x) into users from (
            select f.user_id x from public.follows f where f.news_id = new.id
            union
            select p.id from public.profiles p where new.kind = 'aovivo' and p.notify_live) s
         where x is distinct from auth.uid();
    elsif (new.title, new.subtitle, new.body, new.image, new.author, new.category, new.kind, new.verdict, new.sources, new.timeline,
           new.people, new.chart, new.video, new.coauthors, new.edit_credits, new.corrections)
          is distinct from
          (old.title, old.subtitle, old.body, old.image, old.author, old.category, old.kind, old.verdict, old.sources, old.timeline,
           old.people, old.chart, old.video, old.coauthors, old.edit_credits, old.corrections) then
        k := 'follow';
        t := 'Atualizada: ' || left(new.title, 180);
        b := case when jsonb_array_length(new.corrections) > jsonb_array_length(old.corrections)
                  then 'Uma correção foi publicada na matéria que você segue.'
                  else 'A matéria que você segue foi atualizada.' end;
        select array_agg(f.user_id) into users from public.follows f where f.news_id = new.id and f.user_id is distinct from auth.uid();
    else
        return null;
    end if;
    if users is not null then
        perform public.notify_users(users, k, t, b, 'pages/noticia.html?id=' || new.id::text, new.id);
    end if;
    return null;
end;
$$;
drop trigger if exists news_notify on public.news;
create trigger news_notify after update on public.news for each row execute function public.news_notify();

-- Lockdown: além da auditoria, aviso para os administradores
create or replace function public.set_lockdown(p_on boolean, p_message text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare
    msg text := left(coalesce(trim(p_message), ''), 500);
    who text := coalesce((select p.name from public.profiles p where p.id = auth.uid()), '');
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    update public.site_settings
       set lockdown = coalesce(p_on, false), lockdown_message = msg, changed_at = now(), changed_by_name = who
     where id = 1;
    perform public.audit(case when coalesce(p_on, false) then 'site.lockdown_on' else 'site.lockdown_off' end,
                         'site', '1', 'Modo lockdown', jsonb_build_object('message', left(msg, 200)));
    perform public.notify_admins(case when coalesce(p_on, false) then 'Modo lockdown LIGADO' else 'Modo lockdown desligado' end,
                                 'Por ' || left(who, 80) || case when coalesce(p_on, false) and msg <> '' then ': ' || left(msg, 200) else '.' end,
                                 'pages/admin-seguranca.html');
end;
$$;

-- Push: inscrever e cancelar este aparelho (a conta precisa estar liberada). Até 10 aparelhos.
create or replace function public.push_subscribe(p_endpoint text, p_p256dh text, p_auth text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
    if auth.uid() is null or not public.account_ok() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    insert into public.push_subscriptions (endpoint, user_id, p256dh, auth)
    values (p_endpoint, auth.uid(), p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
    delete from public.push_subscriptions d
     where d.user_id = auth.uid()
       and d.endpoint not in (select s.endpoint from public.push_subscriptions s where s.user_id = auth.uid() order by s.created_at desc limit 10);
end;
$$;
create or replace function public.push_unsubscribe(p_endpoint text)
returns void
language sql security definer set search_path = public
as $$ delete from public.push_subscriptions where endpoint = p_endpoint and user_id = auth.uid(); $$;

-- Chamada pela Function /api/push (com o mesmo segredo do Vault): apaga aparelhos que o serviço
-- de push diz que não existem mais (resposta 404/410).
create or replace function public.push_gone(p_secret text, p_endpoints text[])
returns int
language plpgsql security definer set search_path = public
as $$
declare
    s text;
    n int;
begin
    select v.decrypted_secret into s from vault.decrypted_secrets v where v.name = 'jb_push_hook_secret';
    if s is null or p_secret is null or p_secret <> s then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    delete from public.push_subscriptions where endpoint = any (coalesce(p_endpoints, '{}'));
    get diagnostics n = row_count;
    return n;
end;
$$;

-- ---------- 6. Visitas do site ----------
create table if not exists public.site_visits (
    day      date primary key,
    views    int not null default 0 check (views >= 0),
    visitors int not null default 0 check (visitors >= 0)
);
alter table public.site_visits enable row level security;
revoke all on public.site_visits from anon, authenticated;
grant select on public.site_visits to authenticated;
drop policy if exists "visits: equipe le" on public.site_visits;
create policy "visits: equipe le" on public.site_visits for select to authenticated using ((select public.is_staff()));

-- p_new: primeira visita do dia neste navegador (só quem aceitou as estatísticas manda true)
create or replace function public.hit_site(p_new boolean default false)
returns void
language sql security definer set search_path = public
as $$
    insert into public.site_visits (day, views, visitors)
    select (now() at time zone 'America/Sao_Paulo')::date, 1, case when coalesce(p_new, false) then 1 else 0 end
     where not public.site_locked()
    on conflict (day) do update set views = public.site_visits.views + 1, visitors = public.site_visits.visitors + excluded.visitors;
$$;

-- ---------- Perfis públicos, equipe e Segurança com o professor ----------
create or replace function public.staff_profiles()
returns table (id uuid, name text, role text, bio text, avatar text, created_at timestamptz, badges text[])
language sql stable security definer set search_path = public
as $$
    select p.id, p.name, p.role, p.bio, p.avatar, p.created_at, p.badges
      from public.profiles p
     where (p.role in ('admin', 'coordenador', 'jornalista', 'professor') or cardinality(p.badges) > 0)
       and (not public.site_locked() or public.is_staff())
     order by case p.role when 'admin' then 0 when 'coordenador' then 1 when 'jornalista' then 2 when 'professor' then 3 else 4 end, p.name;
$$;

create or replace function public.list_members(p_query text default '')
returns table (id uuid, name text, email text, role text, created_at timestamptz, badges text[])
language plpgsql stable security definer set search_path = public
as $$
declare q text := '%' || replace(replace(replace(coalesce(trim(p_query), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return query
        select p.id, p.name, u.email::text, p.role, p.created_at, p.badges
          from public.profiles p
          join auth.users u on u.id = p.id
         where p.name ilike q or u.email ilike q
         order by case p.role when 'admin' then 0 when 'coordenador' then 1 when 'jornalista' then 2 when 'professor' then 3 else 4 end,
                  cardinality(p.badges) desc, p.name
         limit 200;
end;
$$;

create or replace function public.security_overview()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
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
                      and to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is not null);
end;
$$;

-- ---------- Privilégios das funções ----------
revoke all on function public.push_dispatch(uuid[], text, text, text, text) from public, anon, authenticated;
revoke all on function public.notify_users(uuid[], text, text, text, text, uuid) from public, anon, authenticated;
revoke all on function public.notify_admins(text, text, text) from public, anon, authenticated;
revoke all on function public.news_clean_labels() from public, anon, authenticated;
revoke all on function public.labels_cleanup() from public, anon, authenticated;
revoke all on function public.audit_labels() from public, anon, authenticated;
revoke all on function public.news_notify() from public, anon, authenticated;
revoke all on function public.follows_limit() from public, anon, authenticated;
revoke all on function public.push_subscribe(text, text, text) from public, anon;
revoke all on function public.push_unsubscribe(text) from public, anon;
revoke all on function public.push_gone(text, text[]) from public;
revoke all on function public.hit_site(boolean) from public;
revoke all on function public.set_member_role(uuid, text) from public, anon;
revoke all on function public.set_member_badges(uuid, text[]) from public, anon;
revoke all on function public.set_lockdown(boolean, text) from public, anon;
revoke all on function public.staff_profiles() from public;
revoke all on function public.list_members(text) from public, anon;
revoke all on function public.security_overview() from public, anon;
grant execute on function public.push_subscribe(text, text, text), public.push_unsubscribe(text) to authenticated;
grant execute on function public.push_gone(text, text[]) to anon, authenticated;
grant execute on function public.hit_site(boolean) to anon, authenticated;
grant execute on function public.set_member_role(uuid, text), public.set_member_badges(uuid, text[]), public.set_lockdown(boolean, text) to authenticated;
grant execute on function public.staff_profiles() to anon, authenticated;
grant execute on function public.list_members(text), public.security_overview() to authenticated;

-- ---------- Push: segredos no Vault (uma vez, no SQL Editor; NÃO deixe os valores em arquivo) ----------
-- select vault.create_secret('https://SEU-SITE.pages.dev/api/push', 'jb_push_hook_url');
-- select vault.create_secret('<o mesmo valor de PUSH_HOOK_SECRET no Cloudflare>', 'jb_push_hook_secret');

-- =====================================================================
-- Contas, moderação e configurações do site: dispositivos conectados, recuperação sem o app
-- autenticador, banimentos e bloqueio de rede, CAPTCHA no servidor, aparência e integrações RSS
-- (igual a supabase/12_contas_moderacao_config.sql; detalhes no cabeçalho daquele arquivo)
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

-- =====================================================================
-- Migração 14 (supabase/14_cor_mensagem_topo.sql): cor da "Mensagem no topo" numa paleta fixa
-- ('' = padrão do tema). Substitui site_status/site_appearance e troca set_site_appearance pela
-- assinatura de 6 parâmetros (a de 5 é removida).
-- =====================================================================
alter table public.site_settings add column if not exists banner_style text not null default '';
alter table public.site_settings drop constraint if exists site_settings_banner_style_check;
alter table public.site_settings add constraint site_settings_banner_style_check
    check (banner_style in ('', 'verde', 'vermelho', 'azul', 'dourado', 'grafite'));

-- Estado público: igual ao da migração 12, mais a cor da faixa (só dentro da agenda, como a mensagem)
create or replace function public.site_status()
returns jsonb
language sql stable security definer set search_path = public
as $$
    select jsonb_build_object('lockdown', s.lockdown, 'message', case when s.lockdown then s.lockdown_message else '' end,
                              'since', case when s.lockdown then s.changed_at end,
                              'educa', s.educa_visible,
                              'decoration', case when on_air then s.decoration else '' end,
                              'banner', case when on_air then s.banner_message else '' end,
                              'banner_style', case when on_air then s.banner_style else '' end)
      from public.site_settings s,
           lateral (select (s.decoration_starts is null or s.decoration_starts <= now())
                       and (s.decoration_ends is null or s.decoration_ends > now()) as on_air) w
     where s.id = 1;
$$;

-- Configuração completa (painel: coordenação lê; só admin muda)
create or replace function public.site_appearance()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
    if not public.is_editor() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    return (select jsonb_build_object('educa', s.educa_visible, 'decoration', s.decoration, 'banner', s.banner_message,
                                      'banner_style', s.banner_style,
                                      'starts', s.decoration_starts, 'ends', s.decoration_ends,
                                      'changed_at', s.appearance_changed_at, 'changed_by', s.appearance_changed_by)
              from public.site_settings s where s.id = 1);
end;
$$;

-- Nova assinatura (6º parâmetro com padrão). A de 5 parâmetros sai: com as duas, uma chamada com
-- 5 argumentos nomeados ficaria ambígua.
drop function if exists public.set_site_appearance(boolean, text, text, timestamptz, timestamptz);
create or replace function public.set_site_appearance(p_educa boolean, p_decoration text, p_banner text, p_starts timestamptz default null,
                                                      p_ends timestamptz default null, p_banner_style text default '')
returns void
language plpgsql security definer set search_path = public
as $$
declare
    banner text := left(regexp_replace(trim(coalesce(p_banner, '')), '[[:cntrl:]]+', ' ', 'g'), 200);
    deco text := coalesce(p_decoration, '');
    tone text := coalesce(p_banner_style, '');
begin
    if not public.is_admin() then
        raise exception 'sem permissão' using errcode = '42501';
    end if;
    if deco not in ('', 'natal', 'ano-novo', 'carnaval', 'pascoa', 'junina', 'independencia') then
        raise exception 'decoração inválida' using errcode = '22023';
    end if;
    if tone not in ('', 'verde', 'vermelho', 'azul', 'dourado', 'grafite') then
        raise exception 'cor da mensagem inválida' using errcode = '22023';
    end if;
    if banner ~ '[<>]' then
        raise exception 'a mensagem não pode ter HTML' using errcode = '22023';
    end if;
    if p_starts is not null and p_ends is not null and p_ends <= p_starts then
        raise exception 'o fim precisa ser depois do início' using errcode = '22023';
    end if;
    update public.site_settings
       set educa_visible = coalesce(p_educa, true), decoration = deco, banner_message = banner, banner_style = tone,
           decoration_starts = p_starts, decoration_ends = p_ends, appearance_changed_at = now(),
           appearance_changed_by = coalesce((select p.name from public.profiles p where p.id = auth.uid()), '')
     where id = 1;
    perform public.audit('site.appearance', 'site', '1', 'Aparência do site',
                         jsonb_build_object('educa', coalesce(p_educa, true), 'decoration', deco, 'banner', left(banner, 120), 'banner_style', tone,
                                            'starts', p_starts, 'ends', p_ends));
end;
$$;
revoke all on function public.set_site_appearance(boolean, text, text, timestamptz, timestamptz, text) from public, anon;
grant execute on function public.set_site_appearance(boolean, text, text, timestamptz, timestamptz, text) to authenticated;
-- site_status e site_appearance mantêm os privilégios anteriores (create or replace não muda)

-- =====================================================================
-- Migração 15 (supabase/15_manchete_so_coordenacao.sql): pela API, só coordenador/admin muda
-- news.featured (manchete); o valor de quem não é da coordenação é ignorado, sem erro.
-- =====================================================================
create or replace function public.news_guard_featured()
returns trigger
language plpgsql set search_path = public
as $$
begin
    if current_user in ('anon', 'authenticated') and not coalesce(public.is_editor(), false) then
        if tg_op = 'INSERT' then
            new.featured := false;
        else
            new.featured := old.featured;
        end if;
    end if;
    return new;
end;
$$;
revoke all on function public.news_guard_featured() from public, anon, authenticated;

drop trigger if exists news_guard_featured on public.news;
create trigger news_guard_featured
    before insert or update on public.news
    for each row execute function public.news_guard_featured();

-- =====================================================================
-- Migração 16 (supabase/16_professor_so_educa.sql): professor só lê o JB Educa e não passa pelo lockdown;
-- is_newsroom() = admin, coordenador, jornalista.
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

-- =====================================================================
-- Migração 17 (supabase/17_mfa_codigos_recuperacao.sql): códigos de recuperação do MFA (hash bcrypt) e
-- recuperação por e-mail com senha, sem códigos válidos e com aprovação de admin para a equipe.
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

-- =====================================================================
-- Migração 18 (supabase/18_denuncias_anonimas.sql): anonimato das denúncias garantido pelo banco.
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

-- =====================================================================
-- Migração 19 (supabase/19_limites_retencao_cargos.sql): limites por conta e por rede, retenção da
-- auditoria, segredos do Vault, CAPTCHA da newsletter, cargos, colunas internas das matérias e órfãos.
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

-- =====================================================================
-- Migração 20 (supabase/20_fotos_de_perfil_storage.sql): foto de perfil no Storage (bucket avatars).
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

-- =====================================================================
-- Migração 21 (supabase/21_rss_automatico.sql): sincronização automática das fontes RSS (pg_cron).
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

-- =====================================================================
-- Migração 22 (supabase/22_monitor_segredos_indices.sql): monitor dos segredos e do RSS automático
-- (pg_cron de hora em hora, avisa os administradores) + índices das chaves estrangeiras.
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
