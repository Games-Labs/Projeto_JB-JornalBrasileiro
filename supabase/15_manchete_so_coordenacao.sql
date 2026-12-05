-- =====================================================================
-- Jornal Brasileiro (JB) — Migração 15: manchete só pela coordenação
-- Rode no SQL Editor de um projeto que já tem as migrações 04 a 12. Idempotente (pode rodar de novo).
-- O mesmo conteúdo está no fim do 01_schema.sql (projeto novo).
--
-- Auditoria de segurança (SECURITY_TOOLS.md, achado médio 1): a política "news: equipe edita" deixa o
-- jornalista e o professor gravarem a linha inteira, e o banco não barrava `featured` (manchete da capa).
-- O editor já esconde o campo de quem não é da coordenação; agora o banco também ignora o valor:
-- pedido pela API de quem não é coordenador/admin mantém a manchete como estava (ou false, se a matéria
-- é nova). Não dá erro, então nenhum salvamento do editor quebra. Data, selos e autor continuam livres
-- para quem escreve (o editor oferece esses campos ao jornalista; a coordenação revisa antes de publicar).
-- SQL Editor, gatilhos e funções SECURITY DEFINER (current_user = dono) não passam por esta regra.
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
