-- Additive R02 service. Apply only after release approval.
create table inner_compass.talent_management_evidence (
 org_id uuid not null references inner_compass.organisations(id),
 id uuid not null default gen_random_uuid(),
 domain text not null check(domain in ('risk','development','progression','succession','critical_role','contribution','signal')),
 person_id uuid, role_ref text, track_ref text not null check(length(trim(track_ref)) between 1 and 160), title text not null check(length(trim(title)) between 1 and 240),
 status text not null check(status in ('open','in_progress','completed','closed')),
 owner text not null check(length(trim(owner)) between 1 and 160),
 review_date date not null, observed_at timestamptz not null,
 source_system text not null check(length(trim(source_system)) between 1 and 120),
 source_ref text not null check(length(trim(source_ref)) between 1 and 240),
 outcome text not null default '', baseline numeric, latest numeric, unit text,
 validation_state text not null default 'pending' check(validation_state in ('pending','validated','rejected')),
 validated_by uuid, validated_at timestamptz,
 primary key(org_id,id), unique(org_id,domain,source_system,source_ref),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id),
 check((domain='critical_role' and person_id is null and role_ref is not null) or (domain<>'critical_role' and person_id is not null)),
 check(domain <> 'succession' or role_ref is not null),
 check((baseline is null and latest is null and unit is null) or (baseline is not null and latest is not null and unit is not null and length(trim(unit))>0)),
 check(validation_state='pending' or (validated_by is not null and validated_at is not null))
);
alter table inner_compass.talent_management_evidence enable row level security;
revoke all on inner_compass.talent_management_evidence from public,anon,authenticated;
create index on inner_compass.talent_management_evidence(org_id,person_id,domain,observed_at desc);
create function inner_compass.r02_management(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r jsonb; k text; cid uuid; oid uuid; existing jsonb; result jsonb; n int:=0; v_state text; v_schema text;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action='organisations' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'name',o.name) order by o.name)
   from inner_compass.organisations o where exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=o.id and m.access_role='hr_admin') and not exists(select 1 from inner_compass.people p where p.org_id=o.id and p.career->>'synthetic'='true')),'[]');
 end if;
 if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') or exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic'='true') then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action='read' then
  return jsonb_build_object(
   'organisation',(select to_jsonb(o) from inner_compass.organisations o where o.id=p_org),
   'people',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'employee_ref',employee_ref,'name',display_name,'team',career->>'department','role',career->>'position') order by display_name),'[]') from inner_compass.people where org_id=p_org),
   'library',(select coalesce(jsonb_agg(to_jsonb(c) order by code),'[]') from inner_compass.competency_library c where org_id=p_org),
   'roles',(select coalesce(jsonb_agg(to_jsonb(c) order by role_ref),'[]') from inner_compass.competency_role_requirements c where org_id=p_org),
   'teams',(select coalesce(jsonb_agg(to_jsonb(c) order by team_ref),'[]') from inner_compass.competency_team_requirements c where org_id=p_org),
   'observations',(select coalesce(jsonb_agg(to_jsonb(c) order by observed_at desc),'[]') from inner_compass.competency_observations c where org_id=p_org),
   'evidence',(select coalesce(jsonb_agg(to_jsonb(c) order by observed_at desc),'[]') from inner_compass.talent_management_evidence c where org_id=p_org),
   'coverage',inner_compass.r02_coverage(p_org));
 elsif p_action in ('import','preview') then
  v_schema:=p_payload->>'schema';
  if v_schema is distinct from 'ic.talent.exchange.v1' or p_payload->>'org_id' is distinct from p_org::text or jsonb_typeof(p_payload->'records') is distinct from 'array' or jsonb_array_length(p_payload->'records') not between 1 and 1000 then raise exception 'Invalid exchange envelope'; end if;
  -- The subtransaction permits a real validation preview, including constraints, without persistence.
  begin
   for r in select value from jsonb_array_elements(p_payload->'records') order by case value->>'kind' when 'competency' then 0 when 'role' then 1 when 'team' then 1 else 2 end loop
    k:=r->>'kind'; cid:=null; oid:=null;
    if k='competency' then
     if coalesce(length(trim(r->>'code')),0) not between 1 and 80 or coalesce(length(trim(r->>'name')),0) not between 1 and 240 or coalesce(length(trim(r->>'scale_version')),0) not between 1 and 80 then raise exception 'Invalid competency definition'; end if;
     insert into inner_compass.competency_library(org_id,code,name,description,scale_version,active)
     values(p_org,trim(r->>'code'),trim(r->>'name'),r->>'description',trim(r->>'scale_version'),coalesce((r->>'active')::boolean,true))
     on conflict(org_id,code) do update set name=excluded.name,description=excluded.description,active=excluded.active where competency_library.scale_version=excluded.scale_version returning id into cid;
     if cid is null then raise exception 'Scale version cannot be overwritten; use a new competency code'; end if;
    elsif k in ('role','team','observation') then
     select id into cid from inner_compass.competency_library where org_id=p_org and code=r->>'competency_code';
     if cid is null then raise exception 'Unknown competency code'; end if;
     if k='role' then
      if coalesce(length(trim(r->>'role_ref')),0) not between 1 and 240 then raise exception 'Invalid role reference'; end if;
      insert into inner_compass.competency_role_requirements values(p_org,trim(r->>'role_ref'),cid,(r->>'required_level')::smallint,coalesce((r->>'critical')::boolean,false))
      on conflict(org_id,role_ref,competency_id) do update set required_level=excluded.required_level,critical=excluded.critical;
     elsif k='team' then
      if coalesce(length(trim(r->>'team_ref')),0) not between 1 and 240 then raise exception 'Invalid team reference'; end if;
      insert into inner_compass.competency_team_requirements values(p_org,trim(r->>'team_ref'),cid,(r->>'required_level')::smallint,(r->>'required_depth')::int,coalesce((r->>'critical')::boolean,false))
      on conflict(org_id,team_ref,competency_id) do update set required_level=excluded.required_level,required_depth=excluded.required_depth,critical=excluded.critical;
     else
      if coalesce(length(trim(r->>'source_system')),0) not between 1 and 120 or coalesce(length(trim(r->>'source_ref')),0) not between 1 and 240 or (r->>'observed_at')::timestamptz>now() or not exists(select 1 from inner_compass.competency_library where org_id=p_org and id=cid and scale_version=r->>'scale_version') then raise exception 'Invalid observation provenance or scale'; end if;
      insert into inner_compass.competency_observations(org_id,person_id,competency_id,observed_level,scale_version,observed_at,source_system,source_ref)
      values(p_org,(r->>'person_id')::uuid,cid,(r->>'observed_level')::smallint,r->>'scale_version',(r->>'observed_at')::timestamptz,trim(r->>'source_system'),trim(r->>'source_ref'))
      on conflict(org_id,person_id,competency_id,source_system,source_ref) do nothing returning id into oid;
      if oid is null and not exists(select 1 from inner_compass.competency_observations where org_id=p_org and person_id=(r->>'person_id')::uuid and competency_id=cid and source_system=trim(r->>'source_system') and source_ref=trim(r->>'source_ref') and observed_level=(r->>'observed_level')::smallint and scale_version=r->>'scale_version' and observed_at=(r->>'observed_at')::timestamptz) then raise exception 'Conflicting observation source'; end if;
     end if;
    elsif k='evidence' then
     if (r->>'observed_at')::timestamptz>now() then raise exception 'Future evidence date'; end if;
     insert into inner_compass.talent_management_evidence(org_id,domain,person_id,role_ref,track_ref,title,status,owner,review_date,observed_at,source_system,source_ref,outcome,baseline,latest,unit)
     values(p_org,r->>'domain',nullif(r->>'person_id','')::uuid,nullif(trim(r->>'role_ref'),''),trim(r->>'track_ref'),trim(r->>'title'),r->>'status',trim(r->>'owner'),(r->>'review_date')::date,(r->>'observed_at')::timestamptz,trim(r->>'source_system'),trim(r->>'source_ref'),coalesce(r->>'outcome',''),(r->>'baseline')::numeric,(r->>'latest')::numeric,nullif(trim(r->>'unit'),''))
     on conflict(org_id,domain,source_system,source_ref) do nothing returning id into oid;
     if oid is null and not exists(select 1 from inner_compass.talent_management_evidence t where t.org_id=p_org and t.domain=r->>'domain' and t.source_system=trim(r->>'source_system') and t.source_ref=trim(r->>'source_ref') and t.person_id is not distinct from nullif(r->>'person_id','')::uuid and t.role_ref is not distinct from nullif(trim(r->>'role_ref'),'') and t.track_ref=trim(r->>'track_ref') and t.title=trim(r->>'title') and t.status=r->>'status' and t.owner=trim(r->>'owner') and t.review_date=(r->>'review_date')::date and t.observed_at=(r->>'observed_at')::timestamptz and t.outcome=coalesce(r->>'outcome','') and t.baseline is not distinct from (r->>'baseline')::numeric and t.latest is not distinct from (r->>'latest')::numeric and t.unit is not distinct from nullif(trim(r->>'unit'),'')) then raise exception 'Conflicting management evidence source'; end if;
    else raise exception 'Unsupported record kind'; end if;
    n:=n+1;
   end loop;
   if p_action='preview' then raise exception using errcode='ZR020',message='Preview rollback'; end if;
   insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r02_exchange_import',jsonb_build_object('actor',auth.uid(),'records',n));
  exception when sqlstate 'ZR020' then null;
  end;
  return jsonb_build_object('records',n,'preview',p_action='preview');
 elsif p_action='validate' then
  v_state:=p_payload->>'state'; oid:=(p_payload->>'id')::uuid;
  if v_state is null or v_state not in ('validated','rejected') then raise exception 'Unsupported validation state'; end if;
  if p_payload->>'kind'='observation' then
   update inner_compass.competency_observations set validation_state=v_state,validated_by=auth.uid(),validated_at=now() where org_id=p_org and id=oid and validation_state='pending';
  elsif p_payload->>'kind'='evidence' then
   update inner_compass.talent_management_evidence set validation_state=v_state,validated_by=auth.uid(),validated_at=now() where org_id=p_org and id=oid and validation_state='pending';
  else raise exception 'Unsupported validation kind'; end if;
  get diagnostics n=row_count; if n<>1 then raise exception 'Pending record not found'; end if;
  insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r02_evidence_review',jsonb_build_object('actor',auth.uid(),'id',oid,'kind',p_payload->>'kind','state',v_state));
  return jsonb_build_object('state',v_state);
 else raise exception 'Unsupported action'; end if;
end $$;
revoke all on function inner_compass.r02_management(uuid,text,jsonb) from public,anon,authenticated;
create function public.ic_r02_management(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select inner_compass.r02_management(p_org,p_action,p_payload) $$;
revoke all on function public.ic_r02_management(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.r02_management(uuid,text,jsonb),public.ic_r02_management(uuid,text,jsonb) to authenticated;
