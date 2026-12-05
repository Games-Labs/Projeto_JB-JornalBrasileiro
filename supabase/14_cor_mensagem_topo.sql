-- =====================================================================
-- Jornal Brasileiro (JB) — Migração 14: cor da "Mensagem no topo" (aba Aparência)
-- Rode no SQL Editor de um projeto que já tem as migrações 04 a 12. Idempotente (pode rodar de novo).
-- O mesmo conteúdo está no fim do 01_schema.sql (projeto novo).
--
-- A faixa da mensagem ganha uma cor escolhida pelo administrador numa PALETA FIXA ('' = padrão do
-- tema, como antes). Cada cor é um par fundo/texto definido no CSS (style.css, "Mensagem no topo"),
-- com versões para o tema escuro e o alto contraste: o contraste do texto fica garantido e nenhum
-- valor de cor livre (CSS arbitrário) chega ao site. Sem esta migração, o site e o painel continuam
-- funcionando com a cor padrão.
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
