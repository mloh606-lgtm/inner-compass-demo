-- R01X: organisation-scoped registration and versioned exchange metadata.
-- Existing canonical products / assignments / results remain authoritative.
create table inner_compass.assessment_exchange_profiles (
 product_id text primary key references inner_compass.products(id),
 owner_org_id uuid references inner_compass.organisations(id),
 adapter_kind text not null check(adapter_kind in ('native','json')),
 contract_version text not null default 'ic.assessment.exchange.v1',
 readiness text not null check(readiness in ('native','draft','json_ready')),
 conformance_version text,
 conformance_at timestamptz,
 created_at timestamptz not null default now()
);
alter table inner_compass.assessment_exchange_profiles enable row level security;
revoke all on table inner_compass.assessment_exchange_profiles from public,anon,authenticated,service_role;
grant select on table inner_compass.assessment_exchange_profiles to service_role;
insert into inner_compass.assessment_exchange_profiles(product_id,adapter_kind,readiness)
select id,case when id='vorse' then 'native' else 'json' end,case when id='vorse' then 'native' else 'json_ready' end
from inner_compass.products where id in ('apx','born','vorse','leadersignature','pipo360');

create table inner_compass.assessment_adapter_versions (
 product_id text not null references inner_compass.assessment_exchange_profiles(product_id),
 assessment_version text not null,
 validated_at timestamptz not null default now(),
 record_count integer not null check(record_count between 1 and 1000),
 primary key(product_id,assessment_version)
);
alter table inner_compass.assessment_adapter_versions enable row level security;
revoke all on table inner_compass.assessment_adapter_versions from public,anon,authenticated,service_role;

create table inner_compass.assessment_dimension_mappings (
 org_id uuid not null references inner_compass.organisations(id),
 product_id text not null references inner_compass.products(id),
 assessment_version text not null,
 mapping_version text not null,
 dimension_map jsonb not null check(jsonb_typeof(dimension_map)='object'),
 created_at timestamptz not null default now(),
 created_by uuid,
 primary key(org_id,product_id,assessment_version,mapping_version)
);
alter table inner_compass.assessment_dimension_mappings enable row level security;
revoke all on table inner_compass.assessment_dimension_mappings from public,anon,authenticated,service_role;

create function inner_compass.r01x_external_ready(p_org uuid,p_product text)
returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from inner_compass.assessment_exchange_profiles f where f.product_id=p_product and (f.owner_org_id is null or f.owner_org_id=p_org) and f.adapter_kind='json' and f.readiness='json_ready' and f.contract_version='ic.assessment.exchange.v1')
$$;
revoke all on function inner_compass.r01x_external_ready(uuid,text) from public,anon,authenticated;

create function inner_compass.r01x_register(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare slug text:=lower(trim(p_payload->>'slug')); title text:=trim(p_payload->>'name'); chan text:=p_payload->>'channel'; pid text; prior inner_compass.products%rowtype;
begin
 if slug is null or slug !~ '^[a-z][a-z0-9_-]{1,39}$' or title is null or length(title) not between 2 and 100 or chan is null or chan not in ('file','api','manual') then raise exception 'Invalid product registration';end if;
 perform 1 from inner_compass.organisations where id=p_org for update; if not found then raise exception 'Unknown organisation'; end if;
 pid:='x_'||replace(p_org::text,'-','')||'_'||slug;
 select * into prior from inner_compass.products where id=pid;
 if found then
  if prior.name<>title or prior.channel<>chan or not exists(select 1 from inner_compass.assessment_exchange_profiles where product_id=pid and owner_org_id=p_org) then raise exception 'Registration identifier conflict';end if;
  return jsonb_build_object('product_id',pid,'duplicate',true);
 end if;
 if exists(select 1 from inner_compass.products p join inner_compass.assessment_exchange_profiles f on p.id=f.product_id where (f.owner_org_id is null or f.owner_org_id=p_org) and lower(p.name)=lower(title)) then raise exception 'Assessment name already registered';end if;
 insert into inner_compass.products(id,name,channel) values(pid,title,chan);
 insert into inner_compass.assessment_exchange_profiles(product_id,owner_org_id,adapter_kind,readiness) values(pid,p_org,'json','draft');
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_registered',jsonb_build_object('product_id',pid,'actor',auth.uid()));
 return jsonb_build_object('product_id',pid,'duplicate',false);
end $$;
revoke all on function inner_compass.r01x_register(uuid,jsonb) from public,anon,authenticated;

-- Validate the actual versioned result envelope shape independently from live candidate IDs.
-- This action never stores the sample or its scores.
create function inner_compass.r01x_certify(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare pid text:=p_payload->>'product_id'; sample jsonb:=p_payload->'sample'; r jsonb; ver text; n int;
begin
 if not exists(select 1 from inner_compass.assessment_exchange_profiles where owner_org_id=p_org and product_id=pid and adapter_kind='json') then raise exception 'Only your registered external instrument can be enabled';end if;
 if jsonb_typeof(sample) is distinct from 'object' or sample->>'schema' is distinct from 'ic.assessment.exchange.v1' or sample->>'org_id' is distinct from p_org::text or jsonb_typeof(sample->'records') is distinct from 'array' or octet_length(sample::text)>2000000 or jsonb_typeof(sample->'source') is distinct from 'string' or coalesce(length(trim(sample->>'source')),0) not between 1 and 200 then raise exception 'Invalid conformance envelope';end if;
 n:=jsonb_array_length(sample->'records');
 if n not between 1 and 1000 or (select count(distinct v->>'assignment_id') from jsonb_array_elements(sample->'records') v)<>n then raise exception 'Invalid conformance record count or duplicate identifiers';end if;
 for r in select value from jsonb_array_elements(sample->'records') loop
  if jsonb_typeof(r) is distinct from 'object' or r->>'product_id' is distinct from pid or coalesce(r->>'assignment_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or coalesce(r->>'person_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or jsonb_typeof(r->'version') is distinct from 'string' or coalesce(length(trim(r->>'version')),0) not between 1 and 200 or jsonb_typeof(r->'native_scores') is distinct from 'object' or r->'native_scores'='{}'::jsonb or (r ? 'dimensions' and jsonb_typeof(r->'dimensions') is distinct from 'object') or (r ? 'strengths' and jsonb_typeof(r->'strengths') is distinct from 'array') or (r ? 'development' and jsonb_typeof(r->'development') is distinct from 'array') or jsonb_typeof(r->'completed_at') is distinct from 'string' or coalesce(r->>'completed_at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$' or (r->>'completed_at')::timestamptz>now() then raise exception 'Invalid conformance record';end if;
  if ver is null then ver:=r->>'version';elsif ver<>r->>'version' then raise exception 'Conformance sample must use one assessment version';end if;
 end loop;
 insert into inner_compass.assessment_adapter_versions(product_id,assessment_version,record_count) values(pid,ver,n) on conflict(product_id,assessment_version) do update set validated_at=now(),record_count=excluded.record_count;
 update inner_compass.assessment_exchange_profiles set readiness='json_ready',conformance_version=ver,conformance_at=now() where product_id=pid and owner_org_id=p_org;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_contract_validated',jsonb_build_object('product_id',pid,'version',ver,'record_count',n,'actor',auth.uid()));
 return jsonb_build_object('product_id',pid,'contract','ic.assessment.exchange.v1','assessment_version',ver,'validated',n);
end $$;
revoke all on function inner_compass.r01x_certify(uuid,jsonb) from public,anon,authenticated;

create function inner_compass.r01x_mapping(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare pid text:=p_payload->>'product_id'; av text:=trim(p_payload->>'assessment_version'); mv text:=trim(p_payload->>'mapping_version'); dm jsonb:=p_payload->'dimension_map'; prior jsonb;
begin
 if not exists(select 1 from inner_compass.assessment_exchange_profiles where product_id=pid and (owner_org_id is null or owner_org_id=p_org)) then raise exception 'Instrument outside organisation catalogue';end if;
 if coalesce(length(av),0) not between 1 and 200 or coalesce(length(mv),0) not between 1 and 80 or jsonb_typeof(dm) is distinct from 'object' or dm='{}'::jsonb or octet_length(dm::text)>20000 then raise exception 'Invalid versioned dimension map';end if;
 if exists(select 1 from jsonb_each(dm) e where length(trim(e.key)) not between 1 and 100 or jsonb_typeof(e.value)<>'string' or length(trim(e.value#>>'{}')) not between 1 and 100) then raise exception 'Dimension map must contain source keys and canonical text labels only';end if;
 select dimension_map into prior from inner_compass.assessment_dimension_mappings where org_id=p_org and product_id=pid and assessment_version=av and mapping_version=mv;
 if found then if prior is distinct from dm then raise exception 'Mapping version already exists with different content';end if;return jsonb_build_object('duplicate',true);end if;
 insert into inner_compass.assessment_dimension_mappings(org_id,product_id,assessment_version,mapping_version,dimension_map,created_by) values(p_org,pid,av,mv,dm,auth.uid());
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_dimension_mapping_proposed',jsonb_build_object('product_id',pid,'assessment_version',av,'mapping_version',mv,'actor',auth.uid()));
 return jsonb_build_object('duplicate',false);
end $$;
revoke all on function inner_compass.r01x_mapping(uuid,jsonb) from public,anon,authenticated;

create or replace function inner_compass.r01_assign_external(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path = '' as $$
declare p_person uuid; p_id uuid; p_product text; p_campaign uuid; p_due date; a inner_compass.assignments%rowtype;
begin
  if jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Invalid assignment payload'; end if;
  p_person:=(p_payload->>'person_id')::uuid; p_id:=(p_payload->>'assignment_id')::uuid;
  p_product:=p_payload->>'product_id'; p_campaign:=nullif(p_payload->>'campaign_id','')::uuid; p_due:=nullif(p_payload->>'due_date','')::date;
  if p_id is null or p_person is null or p_product is null or not inner_compass.r01x_external_ready(p_org,p_product) then raise exception 'Select an external instrument and candidate'; end if;
  -- Serialize retries and duplicate outstanding assignments per candidate.
  perform 1 from inner_compass.people where org_id=p_org and id=p_person and coalesce(career->>'synthetic','false') <> 'true' for update;
  if not found then raise exception 'Candidate not found in selected organisation'; end if;
  if p_campaign is not null and not exists(select 1 from inner_compass.campaigns where org_id=p_org and id=p_campaign) then raise exception 'Campaign not found in selected organisation'; end if;
  select * into a from inner_compass.assignments where org_id=p_org and id=p_id;
  if found then
    if row(a.person_id,a.product_id,a.campaign_id,a.due_date) is distinct from row(p_person,p_product,p_campaign,p_due) then raise exception 'Assignment identifier conflict'; end if;
    return jsonb_build_object('assignment_id',p_id,'duplicate',true);
  end if;
  if exists(select 1 from inner_compass.assignments where org_id=p_org and person_id=p_person and product_id=p_product and status in ('assigned','in_progress')) then raise exception 'An outstanding assignment already exists'; end if;
  insert into inner_compass.assignments(org_id,id,person_id,product_id,campaign_id,due_date,status) values(p_org,p_id,p_person,p_product,p_campaign,p_due,'assigned');
  insert into inner_compass.audit_events(org_id,event_type,assignment_id,details) values(p_org,'assessment_assigned',p_id,jsonb_build_object('product',p_product,'actor',auth.uid()));
  return jsonb_build_object('assignment_id',p_id,'duplicate',false);
end $$;
revoke all on function inner_compass.r01_assign_external(uuid,jsonb) from public,anon,authenticated;

create or replace function inner_compass.r01_receive_external(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path = '' as $$
declare x jsonb; rows jsonb; src text; a inner_compass.assignments%rowtype; response jsonb;
begin
  if jsonb_typeof(p_payload) is distinct from 'object' or p_payload->>'schema' is distinct from 'ic.assessment.exchange.v1' or p_payload->>'org_id' is distinct from p_org::text or octet_length(p_payload::text)>2000000 then raise exception 'Invalid result exchange envelope'; end if;
  if jsonb_typeof(p_payload->'source') is distinct from 'string' then raise exception 'Invalid source type'; end if;
  src:=trim(p_payload->>'source'); rows:=p_payload->'records';
  if src is null or length(src) not between 1 and 200 or lower(src)='synthetic demonstration' or jsonb_typeof(rows) is distinct from 'array' then raise exception 'A real result source and records are required'; end if;
  if jsonb_array_length(rows) not between 1 and 1000 then raise exception 'Batch must contain 1 to 1000 records'; end if;
  if (select count(distinct v->>'assignment_id') from jsonb_array_elements(rows) v)<>jsonb_array_length(rows) then raise exception 'Missing or duplicate assignment identifiers'; end if;
  for x in select v from jsonb_array_elements(rows) v order by v->>'assignment_id' loop
    if jsonb_typeof(x) is distinct from 'object' or x->>'product_id' is null or not inner_compass.r01x_external_ready(p_org,x->>'product_id') then raise exception 'External instruments only; native VORSE must use its own engine'; end if;
    if jsonb_typeof(x->'version') is distinct from 'string' or coalesce(length(trim(x->>'version')),0) not between 1 and 200 or jsonb_typeof(x->'completed_at') is distinct from 'string' or coalesce(x->>'completed_at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$' then raise exception 'Invalid result payload'; end if;
    if exists(select 1 from inner_compass.assessment_exchange_profiles f where f.product_id=x->>'product_id' and f.owner_org_id=p_org) and not exists(select 1 from inner_compass.assessment_adapter_versions v where v.product_id=x->>'product_id' and v.assessment_version=x->>'version') then raise exception 'Instrument version has not passed conformance'; end if;
    if jsonb_typeof(x->'native_scores') is distinct from 'object' or x->'native_scores'='{}'::jsonb or coalesce(x->'native_scores'->>'synthetic','false')='true' or coalesce(x->>'synthetic','false')='true' then raise exception 'Original non-synthetic native scores required'; end if;
    select aa.* into a from inner_compass.assignments aa join inner_compass.people p on p.org_id=aa.org_id and p.id=aa.person_id where aa.org_id=p_org and aa.id=(x->>'assignment_id')::uuid and coalesce(p.career->>'synthetic','false')<>'true';
    if not found or a.person_id::text is distinct from x->>'person_id' or a.product_id is distinct from x->>'product_id' then raise exception 'Assignment identity mismatch'; end if;
  end loop;
  -- Stable lock order; existing receiver performs immutable duplicate/conflict, type, date and status checks, atomic audit.
  select jsonb_agg(v order by v->>'assignment_id') into rows from jsonb_array_elements(rows) v;
  response:=inner_compass.receive_batch(p_org,src,rows);
  insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_batch_received',response||jsonb_build_object('actor',auth.uid(),'source',src));
  return response;
end $$;
revoke all on function inner_compass.r01_receive_external(uuid,jsonb) from public,anon,authenticated;

create function inner_compass.r01x_validate_batch(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare preview jsonb;
begin
 begin preview:=inner_compass.r01_receive_external(p_org,p_payload); raise exception using errcode='Z01X1',message='Rollback validation'; exception when sqlstate 'Z01X1' then null; end;
 return preview-'batch_id'||jsonb_build_object('dry_run',true);
end $$;
revoke all on function inner_compass.r01x_validate_batch(uuid,jsonb) from public,anon,authenticated;

create or replace function inner_compass.r01_bank(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare sandbox constant uuid:='10000000-0000-4000-8000-000000000001';
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')<>'false'
    or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now())) then raise exception 'MFA-verified active session required' using errcode='42501'; end if;
  if p_action='organisations' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'name',o.name) order by o.name) from inner_compass.organisations o where o.id<>sandbox and exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=o.id and m.access_role='hr_admin')),'[]'::jsonb);
  end if;
  if p_org is null or p_org=sandbox or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then raise exception 'HR administrator access required for this organisation' using errcode='42501'; end if;
  if p_action='register' then return inner_compass.r01x_register(p_org,p_payload); end if;
  if p_action='certify' then return inner_compass.r01x_certify(p_org,p_payload); end if;
  if p_action='mapping' then return inner_compass.r01x_mapping(p_org,p_payload); end if;
  if p_action='validate' then return inner_compass.r01x_validate_batch(p_org,p_payload); end if;
  if p_action='assign' then return inner_compass.r01_assign_external(p_org,p_payload); end if;
  if p_action='receive' then return inner_compass.r01_receive_external(p_org,p_payload); end if;
  if p_action<>'read' or p_action is null then raise exception 'Unknown assessment bank action'; end if;
  return jsonb_build_object(
    'schema','ic.assessment.bank.v1',
    'organisation',(select jsonb_build_object('id',o.id,'name',o.name) from inner_compass.organisations o where o.id=p_org),
    'products',(select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'channel',p.channel,'adapter_kind',f.adapter_kind,'contract',f.contract_version,'readiness',f.readiness,'organisation_owned',f.owner_org_id is not null,'conformance_version',f.conformance_version,'conformance_at',f.conformance_at,'validated_versions',coalesce((select jsonb_agg(v.assessment_version order by v.assessment_version) from inner_compass.assessment_adapter_versions v where v.product_id=p.id),'[]'::jsonb)) order by p.name) from inner_compass.products p join inner_compass.assessment_exchange_profiles f on f.product_id=p.id where f.owner_org_id is null or f.owner_org_id=p_org),
    'mappings',coalesce((select jsonb_agg(jsonb_build_object('product_id',product_id,'assessment_version',assessment_version,'mapping_version',mapping_version,'dimension_map',dimension_map,'created_at',created_at) order by product_id,assessment_version,mapping_version) from inner_compass.assessment_dimension_mappings where org_id=p_org),'[]'::jsonb),
    'people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'employee_ref',p.employee_ref,'name',p.display_name) order by p.display_name) from inner_compass.people p where p.org_id=p_org and coalesce(p.career->>'synthetic','false')<>'true'),'[]'::jsonb),
    'campaigns',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name) order by c.name) from inner_compass.campaigns c where c.org_id=p_org),'[]'::jsonb),
    'assignments',coalesce((select jsonb_agg(jsonb_build_object('assignment_id',a.id,'person_id',a.person_id,'employee_ref',p.employee_ref,'name',p.display_name,'product_id',a.product_id,'campaign_id',a.campaign_id,'due_date',a.due_date,'status',a.status,'result',case when r.assignment_id is not null then jsonb_build_object('version',r.version,'source',r.source,'completed_at',r.completed_at,'native_scores',r.native_scores,'dimensions',r.dimensions,'strengths',r.strengths,'development',r.development,'received_at',r.received_at) else null end) order by p.display_name,a.product_id,a.id) from inner_compass.assignments a join inner_compass.people p on p.org_id=a.org_id and p.id=a.person_id left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id where a.org_id=p_org and coalesce(p.career->>'synthetic','false')<>'true'),'[]'::jsonb),
    'batches',coalesce((select jsonb_agg(to_jsonb(b) order by b.created_at desc) from (select id,source,created_at,record_count,accepted_count,duplicate_count from inner_compass.import_batches where org_id=p_org order by created_at desc limit 50)b),'[]'::jsonb)
  );
end $$;
revoke all on function inner_compass.r01_bank(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.r01_bank(uuid,text,jsonb) to authenticated;


-- Backwards-compatible snapshot extension: central catalogue and result provenance.
-- Existing synthetic-only filters, assignments, score payload and response shape retained.
create or replace function public.ic_sandbox_snapshot()
returns jsonb language sql stable set search_path = '' as $$
select jsonb_build_object(
 'products',(select jsonb_agg(jsonb_build_object('id',pr.id,'name',pr.name,'channel',pr.channel) order by pr.name) from inner_compass.products pr join inner_compass.assessment_exchange_profiles f on f.product_id=pr.id where f.owner_org_id is null),
 'people',coalesce(jsonb_agg(to_jsonb(s) order by s.employee_ref),'[]'::jsonb))
from (
 select p.id,p.display_name as name,p.employee_ref,p.career,
 coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'product_id',pr.id,'product',pr.name,'status',a.status,'scores',r.native_scores,'dimensions',r.dimensions,'strengths',r.strengths,'development',r.development,'version',r.version,'source',r.source,'completed_at',r.completed_at))
 from inner_compass.assignments a join inner_compass.products pr on pr.id=a.product_id
 left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id
 where a.org_id=p.org_id and a.person_id=p.id and (r.assignment_id is null or r.source='Synthetic demonstration')),'[]'::jsonb) as assignments
 from inner_compass.people p where p.org_id='10000000-0000-4000-8000-000000000001' and p.career->>'synthetic'='true'
) s;
$$;
