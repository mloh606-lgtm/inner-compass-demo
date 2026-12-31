-- R03 additive extension over the R02 canonical library; no change to assessment scores.
create table inner_compass.competency_scale_definitions (
 org_id uuid not null references inner_compass.organisations(id),
 scale_version text not null check(length(trim(scale_version)) between 1 and 80),
 level_1 text not null check(length(trim(level_1)) between 1 and 500),
 level_2 text not null check(length(trim(level_2)) between 1 and 500),
 level_3 text not null check(length(trim(level_3)) between 1 and 500),
 level_4 text not null check(length(trim(level_4)) between 1 and 500),
 level_5 text not null check(length(trim(level_5)) between 1 and 500),
 created_by uuid not null, created_at timestamptz not null default now(),
 primary key(org_id,scale_version)
);
create table inner_compass.competency_assessment_mappings (
 org_id uuid not null, id uuid not null default gen_random_uuid(),
 competency_id uuid not null, product_id text not null references inner_compass.products(id),
 assessment_version text not null check(length(trim(assessment_version)) between 1 and 120),
 source_dimension text not null check(length(trim(source_dimension)) between 1 and 240),
 mapping_version text not null check(length(trim(mapping_version)) between 1 and 80),
 rationale text not null check(length(trim(rationale)) between 1 and 2000),
 source_ref text not null check(length(trim(source_ref)) between 1 and 240),
 validation_state text not null default 'pending' check(validation_state in ('pending','validated','rejected')),
 created_by uuid not null, created_at timestamptz not null default now(),
 validated_by uuid, validated_at timestamptz,
 primary key(org_id,id), foreign key(org_id,competency_id) references inner_compass.competency_library(org_id,id),
 unique(org_id,competency_id,product_id,assessment_version,source_dimension,mapping_version),
 check(validation_state='pending' or (validated_by is not null and validated_at is not null))
);
alter table inner_compass.competency_scale_definitions enable row level security;
alter table inner_compass.competency_assessment_mappings enable row level security;
revoke all on inner_compass.competency_scale_definitions,inner_compass.competency_assessment_mappings from public,anon,authenticated;
create function inner_compass.r03_management(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r jsonb; k text; u uuid:=auth.uid(); cid uuid; oid uuid; n int:=0; standard jsonb; v_state text; current_data jsonb;
begin
 if u is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action='organisations' then return inner_compass.r02_management(p_org,p_action,p_payload);end if;
 -- R02 gate remains authoritative, including MFA, live session, active membership and isolation.
 if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') or exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic'='true') then raise exception 'Access denied' using errcode='42501';end if;
 if p_action='read' then
  current_data:=inner_compass.r02_management(p_org,'read','{}');
  return current_data||jsonb_build_object(
   'scales',(select coalesce(jsonb_agg(to_jsonb(s) order by scale_version),'[]') from inner_compass.competency_scale_definitions s where org_id=p_org),
   'mappings',(select coalesce(jsonb_agg(to_jsonb(m) order by product_id,assessment_version,source_dimension),'[]') from inner_compass.competency_assessment_mappings m where org_id=p_org),
   'products',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name) order by p.name),'[]') from inner_compass.products p join inner_compass.assessment_exchange_profiles e on p.id=e.product_id where e.owner_org_id is null or e.owner_org_id=p_org));
 elsif p_action='validate' and p_payload->>'kind'='mapping' then
  v_state:=p_payload->>'state';oid:=(p_payload->>'id')::uuid;
  if v_state is null or v_state not in ('validated','rejected') then raise exception 'Unsupported validation state';end if;
  update inner_compass.competency_assessment_mappings set validation_state=v_state,validated_by=u,validated_at=now() where org_id=p_org and id=oid and validation_state='pending' and (v_state='rejected' or created_by<>u);
  get diagnostics n=row_count; if n<>1 then raise exception 'Pending mapping not found or independent reviewer required';end if;
  insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r03_mapping_review',jsonb_build_object('actor',u,'id',oid,'state',v_state));
  return jsonb_build_object('state',v_state);
 elsif p_action in ('preview','import') and p_payload->>'schema'='ic.talent.exchange.v2' then
  if p_payload->>'org_id' is distinct from p_org::text or jsonb_typeof(p_payload->'records') is distinct from 'array' or jsonb_array_length(p_payload->'records') not between 1 and 1000 then raise exception 'Invalid exchange envelope';end if;
  if exists(select 1 from jsonb_array_elements(p_payload->'records') v where v->>'kind' is null or v->>'kind' not in ('scale','competency','role','team','observation','evidence','mapping')) then raise exception 'Unsupported record kind';end if;
  begin
   for r in select value from jsonb_array_elements(p_payload->'records') where value->>'kind'='scale' loop
    insert into inner_compass.competency_scale_definitions(org_id,scale_version,level_1,level_2,level_3,level_4,level_5,created_by)
    values(p_org,trim(r->>'scale_version'),trim(r->>'level_1'),trim(r->>'level_2'),trim(r->>'level_3'),trim(r->>'level_4'),trim(r->>'level_5'),u)
    on conflict(org_id,scale_version) do nothing;
    if not exists(select 1 from inner_compass.competency_scale_definitions s where s.org_id=p_org and s.scale_version=trim(r->>'scale_version') and s.level_1=trim(r->>'level_1') and s.level_2=trim(r->>'level_2') and s.level_3=trim(r->>'level_3') and s.level_4=trim(r->>'level_4') and s.level_5=trim(r->>'level_5')) then raise exception 'Scale version is immutable; register a new version';end if;
   end loop;
   if exists(select 1 from jsonb_array_elements(p_payload->'records') v where v->>'kind'='competency' and not exists(select 1 from inner_compass.competency_scale_definitions s where s.org_id=p_org and s.scale_version=trim(v->>'scale_version')) and not exists(select 1 from inner_compass.competency_library c where c.org_id=p_org and c.code=trim(v->>'code') and c.scale_version=trim(v->>'scale_version'))) then raise exception 'Register the proficiency scale first';end if;
   select coalesce(jsonb_agg(value),'[]') into standard from jsonb_array_elements(p_payload->'records') where value->>'kind' in ('competency','role','team','observation','evidence');
   if jsonb_array_length(standard)>0 then perform inner_compass.r02_management(p_org,'import',jsonb_build_object('schema','ic.talent.exchange.v1','org_id',p_org,'records',standard));end if;
   for r in select value from jsonb_array_elements(p_payload->'records') where value->>'kind'='mapping' loop
    select c.id into cid from inner_compass.competency_library c join inner_compass.competency_scale_definitions s on s.org_id=c.org_id and s.scale_version=c.scale_version where c.org_id=p_org and c.code=r->>'competency_code' and c.active;
    if cid is null then raise exception 'Mapping requires active competency and defined proficiency scale';end if;
    if not exists(select 1 from inner_compass.assessment_exchange_profiles e where e.product_id=r->>'product_id' and (e.owner_org_id is null or e.owner_org_id=p_org)) then raise exception 'Assessment product unavailable';end if;
    insert into inner_compass.competency_assessment_mappings(org_id,competency_id,product_id,assessment_version,source_dimension,mapping_version,rationale,source_ref,created_by)
    values(p_org,cid,r->>'product_id',trim(r->>'assessment_version'),trim(r->>'source_dimension'),trim(r->>'mapping_version'),trim(r->>'rationale'),trim(r->>'source_ref'),u)
    on conflict(org_id,competency_id,product_id,assessment_version,source_dimension,mapping_version) do nothing;
    if not exists(select 1 from inner_compass.competency_assessment_mappings m where m.org_id=p_org and m.competency_id=cid and m.product_id=r->>'product_id' and m.assessment_version=trim(r->>'assessment_version') and m.source_dimension=trim(r->>'source_dimension') and m.mapping_version=trim(r->>'mapping_version') and m.rationale=trim(r->>'rationale') and m.source_ref=trim(r->>'source_ref')) then raise exception 'Mapping version conflict; register a new version';end if;
   end loop;
   n:=jsonb_array_length(p_payload->'records');
   if p_action='preview' then raise exception using errcode='ZR030',message='Preview rollback';end if;
   insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r03_exchange_import',jsonb_build_object('actor',u,'records',n));
  exception when sqlstate 'ZR030' then null;
  end;
  return jsonb_build_object('records',n,'preview',p_action='preview');
 else return inner_compass.r02_management(p_org,p_action,p_payload);end if;
end $$;
revoke all on function inner_compass.r03_management(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.r03_management(uuid,text,jsonb) to authenticated;
create function public.ic_r03_management(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select inner_compass.r03_management(p_org,p_action,p_payload)$$;
revoke all on function public.ic_r03_management(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_r03_management(uuid,text,jsonb) to authenticated;
