-- R05.1 approval-gated migration. No accounts or memberships are created.
-- Transport remains a synthetic-only legacy tenant; only administrative roles
-- are enabled. All authorisation still runs through existing MFA/session gate.
do $r051$
declare old_list constant text := 'not exists(select 1 from inner_compass.people p where p.org_id=o.id and p.career->>''synthetic''=''true'')';
old_access constant text := 'exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>''synthetic''=''true'')';
new_list text; new_access text; f text; signature text;
begin
 if not exists(select 1 from inner_compass.organisations where id='10000000-0000-4000-8000-000000000001' and name='Transport Group') or not exists(select 1 from inner_compass.people where org_id='10000000-0000-4000-8000-000000000001') or exists(select 1 from inner_compass.people where org_id='10000000-0000-4000-8000-000000000001' and career->>'synthetic' is distinct from 'true') then raise exception 'Transport isolation guard failed';end if;
 if not exists(select 1 from pg_constraint where conrelid='inner_compass.user_memberships'::regclass and conname='user_memberships_org_id_check' and pg_get_constraintdef(oid)='CHECK ((org_id <> ''10000000-0000-4000-8000-000000000001''::uuid))') then raise exception 'Unexpected membership constraint';end if;
 alter table inner_compass.user_memberships drop constraint user_memberships_org_id_check;
 alter table inner_compass.user_memberships add constraint user_memberships_org_id_check check(org_id<>'10000000-0000-4000-8000-000000000001'::uuid or access_role in ('system_admin','hr_admin'));
 new_list:='('||old_list||' or (o.id=''10000000-0000-4000-8000-000000000001''::uuid and o.name=''Transport Group'' and exists(select 1 from inner_compass.people p where p.org_id=o.id) and not exists(select 1 from inner_compass.people p where p.org_id=o.id and p.career->>''synthetic'' is distinct from ''true'')))';
 new_access:='('||old_access||' and not (p_org=''10000000-0000-4000-8000-000000000001''::uuid and exists(select 1 from inner_compass.organisations o where o.id=p_org and o.name=''Transport Group'') and not exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>''synthetic'' is distinct from ''true'')))';
 foreach signature in array array['inner_compass.r02_management(uuid,text,jsonb)','inner_compass.r03_management(uuid,text,jsonb)'] loop
  select pg_get_functiondef(signature::regprocedure) into f;
  if strpos(f,old_access)=0 or strpos(f,new_access)>0 or (signature like '%r02%' and (strpos(f,old_list)=0 or strpos(f,new_list)>0)) then raise exception 'Unexpected function version: %',signature;end if;
  f:=replace(f,old_access,new_access);
  if signature like '%r02%' then f:=replace(f,old_list,new_list);end if;
  execute f;
 end loop;
 -- Defense in depth: ALL existing RPCs using authorised_memberships fail closed if Transport is mixed or renamed.
 select pg_get_functiondef('inner_compass.authorised_memberships()'::regprocedure) into f;
 if strpos(f,'where m.user_id=(select auth.uid())')=0 or strpos(f,'Transport Group')>0 then raise exception 'Unexpected authorisation gate';end if;
 f:=replace(f,'where m.user_id=(select auth.uid())','where (m.org_id<>''10000000-0000-4000-8000-000000000001''::uuid or (m.access_role in (''system_admin'',''hr_admin'') and exists(select 1 from inner_compass.organisations o where o.id=m.org_id and o.name=''Transport Group'') and exists(select 1 from inner_compass.people p where p.org_id=m.org_id) and not exists(select 1 from inner_compass.people p where p.org_id=m.org_id and p.career->>''synthetic'' is distinct from ''true''))) and m.user_id=(select auth.uid())');
 execute f;
 -- Legacy public candidate snapshot is intentionally synthetic. Prevent newly
 -- authorised HR administrators from writing real candidate profiles into it.
 select pg_get_functiondef('inner_compass.save_candidate(uuid,uuid,bigint,text,text,jsonb)'::regprocedure) into f;
 if strpos(f,'if p_ref is null')=0 or strpos(f,'Transport candidate register is read-only')>0 then raise exception 'Unexpected candidate writer';end if;
 f:=replace(f,'if p_ref is null','if p_org=''10000000-0000-4000-8000-000000000001''::uuid then raise exception ''Transport candidate register is read-only'' using errcode=''42501''; end if;'||chr(10)||'if p_ref is null');
 execute f;
end $r051$;
