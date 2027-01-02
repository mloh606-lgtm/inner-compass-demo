-- Increment 04: one authoritative instrument per competency; current results by completion date.
-- No stored result, raw score or historical observation is rewritten.
begin;

-- A single owner is claimed atomically when an independent reviewer validates a mapping.
-- Migration deliberately stops on pre-existing conflicting validated owners.
create table inner_compass.assessment_competency_owners(
 org_id uuid not null,
 competency_id uuid not null,
 product_id text not null references inner_compass.products(id),
 primary key(org_id,competency_id),
 foreign key(org_id,competency_id) references inner_compass.competency_library(org_id,id)
);
alter table inner_compass.assessment_competency_owners enable row level security;
revoke all on inner_compass.assessment_competency_owners from public,anon,authenticated;
insert into inner_compass.assessment_competency_owners(org_id,competency_id,product_id)
 select distinct org_id,competency_id,product_id from inner_compass.competency_assessment_mappings where validation_state='validated';

create function inner_compass.claim_assessment_competency_owner() returns trigger
language plpgsql security definer set search_path='' as $$
declare owner_product text;
begin
 if new.validation_state<>'validated' then return new; end if;
 insert into inner_compass.assessment_competency_owners(org_id,competency_id,product_id)
 values(new.org_id,new.competency_id,new.product_id) on conflict(org_id,competency_id) do nothing;
 select product_id into owner_product from inner_compass.assessment_competency_owners
 where org_id=new.org_id and competency_id=new.competency_id for update;
 if owner_product is distinct from new.product_id then
  raise exception 'Competency already belongs to assessment %; resolve ownership before approving this mapping',owner_product using errcode='23505';
 end if;
 return new;
end; $$;
revoke all on function inner_compass.claim_assessment_competency_owner() from public,anon,authenticated;
create trigger assessment_competency_owner_guard before insert or update of validation_state,product_id,competency_id,org_id
on inner_compass.competency_assessment_mappings for each row execute function inner_compass.claim_assessment_competency_owner();

-- Exact timestamp collisions across distinct attempts require reconciliation, not arbitrary tie-breaking.
-- Existing assignment identity and immutable result protections remain in place.
create unique index assessment_result_completion_identity on inner_compass.results(org_id,person_id,product_id,completed_at);
create view inner_compass.assessment_current_results with (security_invoker=true) as
 select distinct on(r.org_id,r.person_id,r.product_id) r.*
 from inner_compass.results r join inner_compass.assignments a
 on (a.org_id,a.id,a.person_id,a.product_id)=(r.org_id,r.assignment_id,r.person_id,r.product_id)
 where a.status='completed' and r.completed_at<=now()
 order by r.org_id,r.person_id,r.product_id,r.completed_at desc;
revoke all on inner_compass.assessment_current_results from public,anon,authenticated;

-- A validated mapping is a label mapping, not a license to convert native scores.
-- Direct transfer is allowed only when the source dimension explicitly supplies
-- {"scale_version":"<registered scale>","level":1..5} on that scale, as a JSON number.
-- A newer instrument version without a validated mapping does not inherit the old score.
create view inner_compass.assessment_current_competencies with (security_invoker=true) as
 with candidates as (
  select r.org_id,r.person_id,r.product_id,r.assignment_id,r.version,r.completed_at,
   c.id competency_id,c.code,c.name,c.scale_version,m.id mapping_id,m.source_dimension,m.validated_by,m.validated_at,
   r.dimensions->m.source_dimension as source_value,
   count(m.id) over(partition by r.org_id,r.assignment_id,c.id,m.validated_at) as mapping_ties,
   row_number() over(partition by r.org_id,r.assignment_id,c.id order by m.validated_at desc nulls last,m.id) as rn
  from inner_compass.assessment_current_results r
  join inner_compass.assessment_competency_owners o on o.org_id=r.org_id and o.product_id=r.product_id
  join inner_compass.competency_library c on (c.org_id,c.id)=(o.org_id,o.competency_id) and c.active
  left join inner_compass.competency_assessment_mappings m on (m.org_id,m.competency_id,m.product_id,m.assessment_version)=(r.org_id,c.id,r.product_id,r.version)
    and m.validation_state='validated'
 ), rated as (
  select *,case
   when mapping_id is null then 'mapping_required'
   when mapping_ties<>1 then 'mapping_conflict'
   when jsonb_typeof(source_value) is distinct from 'object' or source_value->>'scale_version' is distinct from scale_version
      or jsonb_typeof(source_value->'level') is distinct from 'number' or coalesce(source_value->>'level','') !~ '^[1-5]$' then 'scale_or_level_required'
   else 'current' end as evidence_status
  from candidates where rn=1
 )
 select org_id,person_id,product_id,assignment_id,version,completed_at,competency_id,code,name,scale_version,mapping_id,source_dimension,validated_by,validated_at,evidence_status,
 case when evidence_status='current' then (source_value->>'level')::smallint end observed_level
 from rated;
revoke all on inner_compass.assessment_current_competencies from public,anon,authenticated;

-- Current operational observations: assessment-owned competencies only accept the
-- current authoritative result. Unowned competencies retain the existing observation workflow.
-- Stable evidence key is derived from immutable assignment and competency IDs.
create view inner_compass.effective_competency_observations with (security_invoker=true) as
 select o.* from inner_compass.competency_observations o
 where not exists(select 1 from inner_compass.assessment_competency_owners a where (a.org_id,a.competency_id)=(o.org_id,o.competency_id))
 union all
 select c.org_id,md5('ic:assessment:'||c.org_id::text||':'||c.assignment_id::text||':'||c.competency_id::text)::uuid,
 c.person_id,c.competency_id,c.observed_level,c.scale_version,c.completed_at,'IC-AUTHORITATIVE-ASSESSMENT'::text,
 c.assignment_id::text,'validated'::text,c.validated_by,c.validated_at
 from inner_compass.assessment_current_competencies c where c.evidence_status='current';
revoke all on inner_compass.effective_competency_observations from public,anon,authenticated;

-- Dedicated organisation-scoped read API; same MFA/live-session and HR scope as r01.
create function inner_compass.assessment_current_read(p_org uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
  or coalesce(auth.jwt()->>'is_anonymous','false')<>'false'
  or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now()))
  or p_org is null or p_org='10000000-0000-4000-8000-000000000001'::uuid
  or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin')
 then raise exception 'Authorised HR administrator with verified MFA required' using errcode='42501'; end if;
 return jsonb_build_object(
 'assignments',coalesce((select jsonb_agg(r.assignment_id) from inner_compass.assessment_current_results r where r.org_id=p_org),'[]'::jsonb),
 'competencies',coalesce((select jsonb_agg(jsonb_build_object('assignment_id',c.assignment_id,'code',c.code,'name',c.name,'status',c.evidence_status,'level',c.observed_level,'scale_version',c.scale_version)
 order by c.assignment_id,c.code) from inner_compass.assessment_current_competencies c where c.org_id=p_org),'[]'::jsonb));
end; $$;
revoke all on function inner_compass.assessment_current_read(uuid) from public,anon,authenticated;
grant execute on function inner_compass.assessment_current_read(uuid) to authenticated;
create function public.ic_assessment_current(p_org uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select inner_compass.assessment_current_read(p_org);$$;
revoke all on function public.ic_assessment_current(uuid) from public,anon,authenticated;
grant execute on function public.ic_assessment_current(uuid) to authenticated;

CREATE OR REPLACE FUNCTION inner_compass.passport_source(p_org uuid, p_person uuid, p_type text, p_instrument text, p_kind text, p_ref text)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t timestamptz;
begin
 if p_kind='assessment' and p_type='assessment' then
  select completed_at into t from inner_compass.results where org_id=p_org and person_id=p_person and assignment_id::text=p_ref and (nullif(p_instrument,'') is null or product_id=p_instrument);
 elsif p_kind='observation' and p_type='observation' then
  select observed_at into t from inner_compass.effective_competency_observations where org_id=p_org and person_id=p_person and id::text=p_ref and validation_state='validated' and (nullif(p_instrument,'') is null or competency_id::text=p_instrument);
 elsif p_kind='contribution' and p_type='contribution' then
  select observed_at into t from inner_compass.talent_management_evidence where org_id=p_org and person_id=p_person and id::text=p_ref and domain='contribution' and validation_state='validated' and status in ('completed','closed') and (nullif(p_instrument,'') is null or track_ref=p_instrument);
 end if;
 return t;
end $function$;

CREATE OR REPLACE FUNCTION inner_compass.r02_coverage(p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare output jsonb;
begin
if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501'; end if;
with latest as (
select distinct on (o.person_id,o.competency_id) o.person_id,o.competency_id,o.observed_level
from inner_compass.effective_competency_observations o join inner_compass.competency_library c on c.org_id=o.org_id and c.id=o.competency_id and c.scale_version=o.scale_version
where o.org_id=p_org and o.validation_state='validated' and o.observed_at<=now()
order by o.person_id,o.competency_id,o.observed_at desc,o.id desc
), counts as (
select r.team_ref,r.competency_id,c.name,r.required_level,r.required_depth,r.critical,
count(p.id)::int as population,count(l.person_id)::int as evidenced,
count(l.person_id) filter(where l.observed_level>=r.required_level)::int as qualified
from inner_compass.competency_team_requirements r join inner_compass.competency_library c on c.org_id=r.org_id and c.id=r.competency_id
left join inner_compass.people p on p.org_id=r.org_id and p.career->>'department'=r.team_ref
left join latest l on l.person_id=p.id and l.competency_id=r.competency_id
where r.org_id=p_org and c.active
group by r.team_ref,r.competency_id,c.name,r.required_level,r.required_depth,r.critical
)
select coalesce(jsonb_agg(to_jsonb(counts)||jsonb_build_object('coverage_pct',case when evidenced=0 then null else least(100,round(100.0*qualified/required_depth,1)) end,'unverified_people',population-evidenced,'confirmed_shortfall',greatest(0,required_depth-qualified-(population-evidenced)),'observed_single_person_dependency',critical and qualified=1,'evidence_complete',population=evidenced) order by team_ref,name),'[]'::jsonb) into output from counts;
return output;
end $function$;

CREATE OR REPLACE FUNCTION inner_compass.r02_management(p_org uuid, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r jsonb; k text; cid uuid; oid uuid; existing jsonb; result jsonb; n int:=0; v_state text; v_schema text;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action='organisations' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'name',o.name) order by o.name)
   from inner_compass.organisations o where exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=o.id and m.access_role='hr_admin') and (not exists(select 1 from inner_compass.people p where p.org_id=o.id and p.career->>'synthetic'='true') or (o.id='10000000-0000-4000-8000-000000000001'::uuid and o.name='Transport Group' and exists(select 1 from inner_compass.people p where p.org_id=o.id) and not exists(select 1 from inner_compass.people p where p.org_id=o.id and p.career->>'synthetic' is distinct from 'true')))),'[]');
 end if;
 if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') or (exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic'='true') and not (p_org='10000000-0000-4000-8000-000000000001'::uuid and exists(select 1 from inner_compass.organisations o where o.id=p_org and o.name='Transport Group') and not exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic' is distinct from 'true'))) then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action='read' then
  return jsonb_build_object(
   'organisation',(select to_jsonb(o) from inner_compass.organisations o where o.id=p_org),
   'people',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'employee_ref',employee_ref,'name',display_name,'team',career->>'department','role',career->>'position') order by display_name),'[]') from inner_compass.people where org_id=p_org),
   'library',(select coalesce(jsonb_agg(to_jsonb(c) order by code),'[]') from inner_compass.competency_library c where org_id=p_org),
   'roles',(select coalesce(jsonb_agg(to_jsonb(c) order by role_ref),'[]') from inner_compass.competency_role_requirements c where org_id=p_org),
   'teams',(select coalesce(jsonb_agg(to_jsonb(c) order by team_ref),'[]') from inner_compass.competency_team_requirements c where org_id=p_org),
   'observations',(select coalesce(jsonb_agg(to_jsonb(c) order by observed_at desc),'[]') from (select * from inner_compass.effective_competency_observations where org_id=p_org union all select o.* from inner_compass.competency_observations o where o.org_id=p_org and o.validation_state<>'validated' and exists(select 1 from inner_compass.assessment_competency_owners a where (a.org_id,a.competency_id)=(o.org_id,o.competency_id))) c),
   'observation_history',(select coalesce(jsonb_agg(to_jsonb(c) order by observed_at desc),'[]') from inner_compass.competency_observations c where c.org_id=p_org and c.validation_state='validated' and exists(select 1 from inner_compass.assessment_competency_owners a where (a.org_id,a.competency_id)=(c.org_id,c.competency_id))),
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
end $function$;

CREATE OR REPLACE FUNCTION inner_compass.r09_role_requirements(p_org uuid, p_person uuid, p_target text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.code),'[]'::jsonb) from (
 select c.name,c.code,c.scale_version,rr.required_level,rr.critical,
     (select case when count(distinct o.observed_level)=1 then min(o.observed_level) end from inner_compass.effective_competency_observations o where o.org_id=p_org and o.person_id=p_person and o.competency_id=c.id and o.validation_state='validated' and o.scale_version=c.scale_version and o.observed_at=(select max(o2.observed_at) from inner_compass.effective_competency_observations o2 where o2.org_id=p_org and o2.person_id=p_person and o2.competency_id=c.id and o2.validation_state='validated' and o2.scale_version=c.scale_version and o2.observed_at<=now())) observed_level
    from inner_compass.competency_role_requirements rr join inner_compass.competency_library c on (c.org_id,c.id)=(rr.org_id,rr.competency_id) where rr.org_id=p_org and rr.role_ref=p_target and c.active
 ) q
$function$;

CREATE OR REPLACE FUNCTION inner_compass.r09_sources(p_org uuid, p_person uuid)
 RETURNS TABLE(source_key text, label text, observed_at timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select 'assessment:'||r.assignment_id::text,'Assessment · '||p.name||' · '||r.version,r.completed_at from inner_compass.assessment_current_results r join inner_compass.products p on p.id=r.product_id where r.org_id=p_org and r.person_id=p_person and r.completed_at<=now()
 union all
 select 'competency:'||o.id::text,'Competency · '||c.name||' · level '||o.observed_level::text,o.observed_at from inner_compass.effective_competency_observations o join inner_compass.competency_library c on (c.org_id,c.id)=(o.org_id,o.competency_id) where o.org_id=p_org and o.person_id=p_person and o.validation_state='validated' and o.scale_version=c.scale_version and c.active and o.observed_at<=now()
 union all
 select 'portfolio:'||e.id::text,initcap(e.domain)||' · '||e.title,e.observed_at from inner_compass.talent_management_evidence e where e.org_id=p_org and e.person_id=p_person and e.validation_state='validated' and e.domain in ('development','contribution','progression','succession','risk') and e.observed_at<=now()
 union all
 select 'passport:'||e.id::text,'Talent Passport · '||replace(r.evidence_type,'_',' '),e.observed_at from inner_compass.passport_evidence e join inner_compass.curriculum_requirements r on (r.org_id,r.pathway_id,r.version,r.id)=(e.org_id,e.pathway_id,e.version,e.requirement_id)
 where e.org_id=p_org and e.person_id=p_person and e.validation_state='validated' and e.observed_at<=now() and (e.source_kind='manual' or inner_compass.passport_source(e.org_id,e.person_id,r.evidence_type,r.instrument_ref,e.source_kind,e.source_ref)=e.observed_at)
 union all
 select 'succession:'||n.id::text,'Approved succession nomination · '||p.title,n.reviewed_at from inner_compass.succession_nominations n join inner_compass.succession_positions p on (p.org_id,p.id)=(n.org_id,n.position_id) where n.org_id=p_org and n.person_id=p_person and n.status='approved' and n.reviewed_at<=now() and p.active
$function$;

notify pgrst,'reload schema';
commit;
