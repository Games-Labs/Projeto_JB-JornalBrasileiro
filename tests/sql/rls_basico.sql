-- =====================================================================
-- JB — Bateria básica de RLS e privilégios (roda no SQL Editor do Supabase e NÃO grava nada:
-- tudo acontece numa transação que termina com erro de propósito, mostrando o resultado).
-- Resultado esperado: "RESULTADO: N de N ok". Cada falha aparece como "FALHOU: ...".
-- Não usa contas reais: as "pessoas" do teste são claims inventadas (visitante e leitor sem perfil).
-- =====================================================================
do $rls$
declare
    ok int := 0; total int := 0; falhas text := '';
    nid uuid := (select id from public.news where status = 'publicada' and date <= now() limit 1);
    tem19 boolean := exists (select 1 from pg_proc where proname = 'news_staff_meta');
    n bigint;
begin
    perform set_config('request.headers', '{"x-forwarded-for":"198.51.100.20"}', true);

    -- ---------- Visitante (anon) ----------
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;

    total := total + 1;
    begin perform 1 from public.reports limit 1; falhas := falhas || ' FALHOU:anon_le_denuncias'; exception when insufficient_privilege then ok := ok + 1; end;
    total := total + 1;
    begin perform 1 from public.newsletter limit 1; falhas := falhas || ' FALHOU:anon_le_newsletter'; exception when insufficient_privilege then ok := ok + 1; end;
    total := total + 1;
    begin perform 1 from public.audit_log limit 1; falhas := falhas || ' FALHOU:anon_le_auditoria'; exception when insufficient_privilege then ok := ok + 1; end;
    total := total + 1;
    select count(*) into n from public.news where status <> 'publicada' or date > now();
    if n = 0 then ok := ok + 1; else falhas := falhas || ' FALHOU:anon_ve_rascunho(' || n || ')'; end if;
    total := total + 1;
    begin insert into public.news (title) values ('x'); falhas := falhas || ' FALHOU:anon_cria_materia'; exception when others then ok := ok + 1; end;
    total := total + 1;
    begin insert into public.comments (news_id, text) values (nid, 'x'); falhas := falhas || ' FALHOU:anon_comenta'; exception when others then ok := ok + 1; end;
    total := total + 1;
    begin perform public.set_member_role(gen_random_uuid(), 'coordenador'); falhas := falhas || ' FALHOU:anon_muda_cargo'; exception when others then ok := ok + 1; end;
    total := total + 1;
    begin perform public.security_overview(); falhas := falhas || ' FALHOU:anon_painel_seguranca'; exception when others then ok := ok + 1; end;
    if tem19 then
        total := total + 1;
        begin perform created_by from public.news limit 1; falhas := falhas || ' FALHOU:anon_le_created_by'; exception when insufficient_privilege then ok := ok + 1; end;
    end if;
    reset role;

    -- ---------- Leitor sem perfil (conta inventada) ----------
    perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    total := total + 1;
    begin update public.news set title = title where id = nid; get diagnostics n = row_count;
          if n = 0 then ok := ok + 1; else falhas := falhas || ' FALHOU:leitor_edita_materia'; end if;
    exception when others then ok := ok + 1; end;
    total := total + 1;
    begin update public.profiles set role = 'admin'; get diagnostics n = row_count;
          if n = 0 then ok := ok + 1; else falhas := falhas || ' FALHOU:leitor_vira_admin'; end if;
    exception when others then ok := ok + 1; end;
    total := total + 1;
    select count(*) into n from public.reports;
    if n = 0 then ok := ok + 1; else falhas := falhas || ' FALHOU:leitor_le_denuncias'; end if;
    total := total + 1;
    begin perform public.set_lockdown(true, 'teste'); falhas := falhas || ' FALHOU:leitor_liga_lockdown'; exception when others then ok := ok + 1; end;
    total := total + 1;
    begin perform public.admin_users('', '', 10, 0); falhas := falhas || ' FALHOU:leitor_lista_contas'; exception when others then ok := ok + 1; end;
    reset role;

    raise exception 'RESULTADO: % de % ok%', ok, total, case when falhas = '' then '' else ' |' || falhas end;
end;
$rls$;
