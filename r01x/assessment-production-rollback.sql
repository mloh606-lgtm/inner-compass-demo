begin;
set local lock_timeout='5s';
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
  select observed_at into t from inner_compass.competency_observations where org_id=p_org and person_id=p_person and id::text=p_ref and validation_state='validated' and (nullif(p_instrument,'') is null or competency_id::text=p_instrument);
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
from inner_compass.competency_observations o join inner_compass.competency_library c on c.org_id=o.org_id and c.id=o.competency_id and c.scale_version=o.scale_version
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
end $function$;

CREATE OR REPLACE FUNCTION inner_compass.r09_campaigns(p_org uuid, p_action text, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); cid uuid; pid uuid; item uuid; k text; target text; title text; r inner_compass.campaign_reviews%rowtype; member inner_compass.campaign_review_members%rowtype; ids uuid[]; refs text[]; snapshots jsonb; expected bigint; outcome text; n int:=0; skipped int:=0; product text; source jsonb; action_title_value text; action_owner_value text; action_due_value date; decision_value text; event_name text:=p_action;
begin
 if actor is null or p_org is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then raise exception 'HR administrator access required' using errcode='42501';end if;
 if p_payload is null or jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>64000 then raise exception 'Invalid payload';end if;
 if p_action='read' then return jsonb_build_object('org_id',p_org,
 'campaigns',coalesce((select jsonb_agg(to_jsonb(q) order by q.name,q.id) from (
 select c.id,c.name,r0.kind,r0.stage,r0.start_date,r0.due_date,r0.target_ref,r0.criteria,
 (select count(distinct a.person_id) from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=c.id and a.status<>'cancelled') as assigned_people,
 (select count(*) from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=c.id and a.status<>'cancelled') as assignments,
 (select count(*) from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=c.id and a.status='completed') as completed,
 (select count(*) from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=c.id) as participants,
 (select count(*) from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=c.id and m.state='decided') as decided,
 (select count(*) from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=c.id and m.action_state='open') as actions_open
 from inner_compass.campaigns c left join inner_compass.campaign_reviews r0 on (r0.org_id,r0.campaign_id)=(c.org_id,c.id) where c.org_id=p_org) q),'[]'::jsonb),
 'people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'role',p.career->>'position','team',p.career->>'department') order by p.display_name,p.id) from inner_compass.people p where p.org_id=p_org),'[]'::jsonb),
 'products',case when p_org='10000000-0000-4000-8000-000000000001'::uuid then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name) order by p.name) from inner_compass.products p where inner_compass.r01x_external_ready(p_org,p.id)),'[]'::jsonb) end,
 'role_refs',coalesce((select jsonb_agg(q.role_ref order by q.role_ref) from (select distinct role_ref from inner_compass.competency_role_requirements where org_id=p_org) q),'[]'::jsonb),
 'positions',coalesce((select jsonb_agg(jsonb_build_object('code',p.position_code,'title',p.title) order by p.title) from inner_compass.succession_positions p where p.org_id=p_org and p.active),'[]'::jsonb));end if;
 cid:=(p_payload->>'campaign_id')::uuid;
 if cid is null then raise exception 'Select campaign';end if;
 if p_action in ('create','adopt') then
  k:=p_payload->>'kind'; target:=trim(coalesce(p_payload->>'target_ref',''));title:=trim(coalesce(p_payload->>'name',''));
  if k is null or k not in ('assessment','talent_review','promotion','succession') then raise exception 'Select cycle type';end if;
  if k='promotion' and not exists(select 1 from inner_compass.competency_role_requirements x where x.org_id=p_org and x.role_ref=target) then raise exception 'Select a registered target role';end if;
  if k='succession' and target<>'' and not exists(select 1 from inner_compass.succession_positions x where x.org_id=p_org and x.position_code=target and x.active) then raise exception 'Select active succession position';end if;
  if k not in ('promotion','succession') and target<>'' then raise exception 'Target not applicable';end if;
  if p_action='create' then
   if length(title) not between 1 and 160 then raise exception 'Campaign name required (160 characters maximum)';end if;
   insert into inner_compass.campaigns(org_id,id,name) values(p_org,cid,title);
  else
   perform 1 from inner_compass.campaigns c where c.org_id=p_org and c.id=cid for update;if not found then raise exception 'Campaign not found' using errcode='42501';end if;
  end if;
  insert into inner_compass.campaign_reviews(org_id,campaign_id,kind,start_date,due_date,criteria,target_ref,created_by) values(p_org,cid,k,(p_payload->>'start_date')::date,(p_payload->>'due_date')::date,trim(p_payload->>'criteria'),target,actor);
  -- Reuse the existing assigned cohort without changing assessments.
  insert into inner_compass.campaign_review_members(org_id,campaign_id,person_id,enrolled_by)
   select distinct p_org,cid,a.person_id,actor from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.status<>'cancelled' on conflict do nothing;
  get diagnostics n=row_count;
 elsif p_action='detail' then
  if not exists(select 1 from inner_compass.campaigns c where c.org_id=p_org and c.id=cid) then raise exception 'Campaign not found' using errcode='42501';end if;
  return jsonb_build_object('org_id',p_org,'campaign_id',cid,'review',(select to_jsonb(x) from inner_compass.campaign_reviews x where x.org_id=p_org and x.campaign_id=cid),
   'members',coalesce((select jsonb_agg(to_jsonb(m)||jsonb_build_object('name',p.display_name,'role',p.career->>'position','team',p.career->>'department','calibrated_by_label',(select u.email from auth.users u where u.id=m.calibrated_by),'decided_by_label',(select u.email from auth.users u where u.id=m.decided_by),'completed_by_label',(select u.email from auth.users u where u.id=m.completed_by)) order by p.display_name,p.id) from inner_compass.campaign_review_members m join inner_compass.people p on (p.org_id,p.id)=(m.org_id,m.person_id) where m.org_id=p_org and m.campaign_id=cid),'[]'::jsonb),
   'assignments',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'person_id',a.person_id,'name',p.display_name,'product',pr.name,'status',a.status,'due_date',a.due_date,'result_available',exists(select 1 from inner_compass.results rs where rs.org_id=p_org and rs.assignment_id=a.id)) order by p.display_name,pr.name,a.id) from inner_compass.assignments a join inner_compass.people p on (p.org_id,p.id)=(a.org_id,a.person_id) join inner_compass.products pr on pr.id=a.product_id where a.org_id=p_org and a.campaign_id=cid),'[]'::jsonb));
 else
  select * into r from inner_compass.campaign_reviews x where x.org_id=p_org and x.campaign_id=cid for update;
  if not found then raise exception 'Review cycle not found' using errcode='42501';end if;
  if p_action='evidence' then
   pid:=(p_payload->>'person_id')::uuid;
   if pid is null or not exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and m.person_id=pid) then raise exception 'Participant not found' using errcode='42501';end if;
   return jsonb_build_object('sources',coalesce((select jsonb_agg(to_jsonb(q) order by q.observed_at desc,q.source_key) from (select * from inner_compass.r09_sources(p_org,pid) order by observed_at desc,source_key limit 200) q),'[]'::jsonb),
   'role_requirements',case when r.kind='promotion' then inner_compass.r09_role_requirements(p_org,pid,r.target_ref) else '[]'::jsonb end);end if;
  if r.stage='closed' then raise exception 'Cycle is closed';end if;
  if p_action='add_people' then
   if jsonb_typeof(p_payload->'person_ids') is distinct from 'array' or jsonb_array_length(p_payload->'person_ids') not between 1 and 100 then raise exception 'Select 1–100 people';end if;
   select array_agg(distinct v::uuid order by v::uuid) into ids from jsonb_array_elements_text(p_payload->'person_ids') j(v);
   if exists(select 1 from unnest(ids) x(id) where not exists(select 1 from inner_compass.people p where p.org_id=p_org and p.id=x.id)) then raise exception 'Candidate outside organisation' using errcode='42501';end if;
   insert into inner_compass.campaign_review_members(org_id,campaign_id,person_id,enrolled_by) select p_org,cid,x,actor from unnest(ids) x on conflict do nothing;get diagnostics n=row_count;
  elsif p_action='link_assignments' then
   insert into inner_compass.campaign_review_members(org_id,campaign_id,person_id,enrolled_by) select distinct p_org,cid,a.person_id,actor from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.status<>'cancelled' on conflict do nothing;get diagnostics n=row_count;
  elsif p_action='open' then
   if r.stage<>'draft' or not exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid) then raise exception 'Draft cycle with an enrolled cohort required';end if;
   update inner_compass.campaign_reviews set stage='open' where org_id=p_org and campaign_id=cid;
  elsif p_action='close' then
   if r.stage<>'open' or not exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid) or exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and (m.state<>'decided' or m.action_state='open')) then raise exception 'Record all decisions and complete follow-ups before closing';end if;
   if exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.status in ('assigned','in_progress')) then raise exception 'Outstanding assessment assignments must be resolved in Assessment Bank';end if;
   update inner_compass.campaign_reviews set stage='closed',closed_by=actor,closed_at=now() where org_id=p_org and campaign_id=cid;
  elsif p_action='allocate' then
   if r.stage<>'open' or p_org='10000000-0000-4000-8000-000000000001'::uuid then raise exception 'Open non-Transport cycle required; use existing Transport assignments only' using errcode='42501';end if;
   product:=p_payload->>'product_id';
   if product is null or not inner_compass.r01x_external_ready(p_org,product) then raise exception 'External instrument not ready';end if;
   if (p_payload->>'due_date') is null or (p_payload->>'due_date')::date<current_date then raise exception 'Valid due date required';end if;
   if jsonb_typeof(p_payload->'person_ids') is distinct from 'array' or jsonb_array_length(p_payload->'person_ids') not between 1 and 100 then raise exception 'Select 1–100 participants';end if;
   select array_agg(distinct v::uuid order by v::uuid) into ids from jsonb_array_elements_text(p_payload->'person_ids') j(v);
   foreach item in array ids loop
    if not exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and m.person_id=item and m.state<>'decided') then raise exception 'Participant not available' using errcode='42501';end if;
    if exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.person_id=item and a.product_id=product and a.status<>'cancelled') then skipped:=skipped+1;
    else perform public.ic_r01_bank(p_org,'assign',jsonb_build_object('person_id',item,'assignment_id',gen_random_uuid(),'product_id',product,'campaign_id',cid,'due_date',p_payload->>'due_date'));n:=n+1;end if;
   end loop;
  else
   pid:=(p_payload->>'person_id')::uuid;expected:=(p_payload->>'revision')::bigint;
   select * into member from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and m.person_id=pid for update;
   if not found then raise exception 'Participant not found' using errcode='42501';end if;
   if expected is null or expected<>member.revision then raise exception 'Record changed; reload and review' using errcode='40001';end if;
   if p_action='remove_person' and r.stage='draft' and member.state='pending' then
    if exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.person_id=pid and a.status<>'cancelled') then raise exception 'Existing campaign assignment; resolve it first';end if;
    delete from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and m.person_id=pid;
   elsif p_action='calibrate' and r.stage='open' and member.state in ('pending','calibrated') then
    if length(trim(coalesce(p_payload->>'panel',''))) not between 1 and 400 or length(trim(coalesce(p_payload->>'note',''))) not between 1 and 2000 then raise exception 'Panel and calibration note required';end if;
    if jsonb_typeof(p_payload->'evidence_keys') is distinct from 'array' or jsonb_array_length(p_payload->'evidence_keys')>20 then raise exception 'Select up to 20 evidence records';end if;
    select coalesce(array_agg(distinct j.v),'{}'::text[]) into refs from jsonb_array_elements_text(p_payload->'evidence_keys') j(v);
    select coalesce(jsonb_agg(to_jsonb(s) order by s.source_key),'[]'::jsonb) into snapshots from inner_compass.r09_sources(p_org,pid) s where s.source_key=any(refs);
    if jsonb_array_length(snapshots)<>cardinality(refs) then raise exception 'Evidence unavailable or outside participant scope' using errcode='42501';end if;
    update inner_compass.campaign_review_members set state='calibrated',panel=trim(p_payload->>'panel'),calibration_note=trim(p_payload->>'note'),evidence=snapshots,role_requirements_snapshot=case when r.kind='promotion' then inner_compass.r09_role_requirements(p_org,pid,r.target_ref) else '[]'::jsonb end,calibrated_by=actor,calibrated_at=now(),revision=revision+1 where org_id=p_org and campaign_id=cid and person_id=pid;
   elsif p_action='decide' and r.stage='open' and member.state='calibrated' then
    decision_value:=p_payload->>'decision';outcome:=trim(coalesce(p_payload->>'rationale',''));
    if decision_value is null or decision_value not in ('no_change','development','recommend','defer') or length(outcome) not between 1 and 2000 then raise exception 'Human decision and rationale required';end if;
    if r.kind='promotion' and decision_value<>'defer' and member.role_requirements_snapshot is distinct from inner_compass.r09_role_requirements(p_org,pid,r.target_ref) then raise exception 'Target-role evidence changed; recalibrate before deciding';end if;
    if decision_value<>'defer' and (jsonb_array_length(member.evidence)=0 or exists(select 1 from jsonb_array_elements(member.evidence) x where not exists(select 1 from inner_compass.r09_sources(p_org,pid) s where s.source_key=x->>'source_key' and s.observed_at=(x->>'observed_at')::timestamptz))) then raise exception 'Current validated evidence required; recalibrate or defer';end if;
    action_title_value:=trim(coalesce(p_payload->>'action_title',''));action_owner_value:=trim(coalesce(p_payload->>'action_owner',''));action_due_value:=nullif(p_payload->>'action_due','')::date;
    if decision_value<>'no_change' or action_title_value<>'' or action_owner_value<>'' or action_due_value is not null then
     if length(action_title_value) not between 1 and 240 or length(action_owner_value) not between 1 and 200 or action_due_value is null or action_due_value<current_date then raise exception 'Follow-up action, owner and valid due date required';end if;
    end if;
    update inner_compass.campaign_review_members set state='decided',decision=decision_value,rationale=outcome,decided_by=actor,decided_at=now(),action_title=action_title_value,action_owner=action_owner_value,action_due=action_due_value,action_state=case when action_due_value is null then 'not_required' else 'open' end,revision=revision+1 where org_id=p_org and campaign_id=cid and person_id=pid;
   elsif p_action='complete_action' and r.stage='open' and member.state='decided' and member.action_state='open' then
    outcome:=trim(coalesce(p_payload->>'outcome',''));if length(outcome) not between 1 and 2000 then raise exception 'Documented follow-up outcome required';end if;
    if nullif(p_payload->>'source_key','') is not null then
     select to_jsonb(s) into source from inner_compass.r09_sources(p_org,pid) s where s.source_key=p_payload->>'source_key';
     if source is null then raise exception 'Evidence unavailable or outside participant scope' using errcode='42501';end if;
    end if;
    update inner_compass.campaign_review_members set action_state='completed',action_outcome=outcome,action_source=source,completed_by=actor,completed_at=now(),revision=revision+1 where org_id=p_org and campaign_id=cid and person_id=pid;
   else raise exception 'Action not allowed for current cycle/participant state';end if;
  end if;
 end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r09_'||event_name,jsonb_build_object('actor',actor,'campaign_id',cid,'person_id',pid,'affected',n,'skipped',skipped,'expected_revision',expected));
 return jsonb_build_object('ok',true,'campaign_id',cid,'affected',n,'skipped',skipped);
end $function$;

CREATE OR REPLACE FUNCTION inner_compass.r09_role_requirements(p_org uuid, p_person uuid, p_target text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.code),'[]'::jsonb) from (
 select c.name,c.code,c.scale_version,rr.required_level,rr.critical,
     (select case when count(distinct o.observed_level)=1 then min(o.observed_level) end from inner_compass.competency_observations o where o.org_id=p_org and o.person_id=p_person and o.competency_id=c.id and o.validation_state='validated' and o.scale_version=c.scale_version and o.observed_at=(select max(o2.observed_at) from inner_compass.competency_observations o2 where o2.org_id=p_org and o2.person_id=p_person and o2.competency_id=c.id and o2.validation_state='validated' and o2.scale_version=c.scale_version and o2.observed_at<=now())) observed_level
    from inner_compass.competency_role_requirements rr join inner_compass.competency_library c on (c.org_id,c.id)=(rr.org_id,rr.competency_id) where rr.org_id=p_org and rr.role_ref=p_target and c.active
 ) q
$function$;

CREATE OR REPLACE FUNCTION inner_compass.r09_sources(p_org uuid, p_person uuid)
 RETURNS TABLE(source_key text, label text, observed_at timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select 'assessment:'||r.assignment_id::text,'Assessment · '||p.name||' · '||r.version,r.completed_at from inner_compass.results r join inner_compass.products p on p.id=r.product_id where r.org_id=p_org and r.person_id=p_person and r.completed_at<=now()
 union all
 select 'competency:'||o.id::text,'Competency · '||c.name||' · level '||o.observed_level::text,o.observed_at from inner_compass.competency_observations o join inner_compass.competency_library c on (c.org_id,c.id)=(o.org_id,o.competency_id) where o.org_id=p_org and o.person_id=p_person and o.validation_state='validated' and o.scale_version=c.scale_version and c.active and o.observed_at<=now()
 union all
 select 'portfolio:'||e.id::text,initcap(e.domain)||' · '||e.title,e.observed_at from inner_compass.talent_management_evidence e where e.org_id=p_org and e.person_id=p_person and e.validation_state='validated' and e.domain in ('development','contribution','progression','succession','risk') and e.observed_at<=now()
 union all
 select 'passport:'||e.id::text,'Talent Passport · '||replace(r.evidence_type,'_',' '),e.observed_at from inner_compass.passport_evidence e join inner_compass.curriculum_requirements r on (r.org_id,r.pathway_id,r.version,r.id)=(e.org_id,e.pathway_id,e.version,e.requirement_id)
 where e.org_id=p_org and e.person_id=p_person and e.validation_state='validated' and e.observed_at<=now() and (e.source_kind='manual' or inner_compass.passport_source(e.org_id,e.person_id,r.evidence_type,r.instrument_ref,e.source_kind,e.source_ref)=e.observed_at)
 union all
 select 'succession:'||n.id::text,'Approved succession nomination · '||p.title,n.reviewed_at from inner_compass.succession_nominations n join inner_compass.succession_positions p on (p.org_id,p.id)=(n.org_id,n.position_id) where n.org_id=p_org and n.person_id=p_person and n.status='approved' and n.reviewed_at<=now() and p.active
$function$;

CREATE OR REPLACE FUNCTION public.ic_r075_passport(p_org uuid, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare scope text:=coalesce(p_payload->>'scope','hr'); person uuid; path uuid; ver int; req uuid; kind text; ref text; t timestamptz; r inner_compass.curriculum_requirements%rowtype; ev inner_compass.passport_evidence%rowtype; ac inner_compass.passport_actions%rowtype; roles text[]; people uuid[]; hr boolean; owner uuid; role_name text; state text; record_id uuid; 
begin
 if auth.uid() is null or octet_length(coalesce(p_payload,'{}')::text)>16000 then raise exception 'Access denied' using errcode='42501';end if;
 select array_agg(access_role) into roles from inner_compass.authorised_memberships() where org_id=p_org;
 hr:=coalesce('hr_admin'=any(roles),false);
 if roles is null or not ((scope='hr' and hr) or (scope='employee' and 'employee'=any(roles)) or (scope='reviewer' and roles && array['coach','assessor'])) then raise exception 'Access denied' using errcode='42501';end if;
 select coalesce(array_agg(p.id),'{}'::uuid[]) into people from inner_compass.people p where p.org_id=p_org and ((scope='hr' and hr) or (scope='employee' and inner_compass.can_access_candidate(p_org,p.id,'employee')) or (scope='reviewer' and (inner_compass.can_access_candidate(p_org,p.id,'coach') or inner_compass.can_access_candidate(p_org,p.id,'assessor'))));
 if p_action='transport_link' then
  -- Named authenticated HR explicitly confirms this isolated operational dataset.
  if scope<>'hr' or p_org<>'10000000-0000-4000-8000-000000000001'::uuid or p_payload->>'confirm' is distinct from 'Link existing Transport records' or not exists(select 1 from inner_compass.people p where p.org_id=p_org) or exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic' is distinct from 'true') then raise exception 'Transport-only explicit approval required' using errcode='42501';end if;
  perform pg_advisory_xact_lock(hashtext('ic-r075-transport-link'));
  path:='75000000-0000-4000-8000-000000000001';
  if exists(select 1 from inner_compass.curriculum_pathways p where p.org_id=p_org and p.id=path) then return jsonb_build_object('ok',true,'already_linked',true);end if;
  if exists(select 1 from inner_compass.curriculum_assignments a join inner_compass.curriculum_pathways p on (p.org_id,p.id,p.version)=(a.org_id,a.pathway_id,a.version) where a.org_id=p_org and p.status='approved') then raise exception 'Existing approved assignments must not be overwritten';end if;
  insert into inner_compass.curriculum_pathways(org_id,id,version,name,status,approved_by,approved_at) values(p_org,path,1,'Transport Group discovery pathway','approved',auth.uid(),now());
  insert into inner_compass.curriculum_requirements(org_id,pathway_id,version,id,gate,evidence_type,instrument_ref,mandatory,validation_required) values
   (p_org,path,1,'75000000-0000-4000-8000-000000000011',1,'identity',null,true,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000012',2,'career',null,true,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000013',3,'assessment','apx',true,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000014',4,'observation',null,true,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000015',5,'management_review',null,true,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000016',3,'assessment','born',false,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000017',3,'assessment','leadersignature',false,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000018',3,'assessment','vorse',false,true),
   (p_org,path,1,'75000000-0000-4000-8000-000000000019',4,'contribution',null,true,true);
  insert into inner_compass.curriculum_assignments(org_id,person_id,pathway_id,version,assigned_by) select p_org,p.id,path,1,auth.uid() from inner_compass.people p where p.org_id=p_org;
  -- Existing records only. Links remain pending until accountable HR validation.
  insert into inner_compass.passport_evidence(org_id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at,submitted_by)
   select p_org,a.person_id,path,1,rq.id,'assessment',a.assignment_id::text,a.completed_at,auth.uid() from inner_compass.results a join inner_compass.curriculum_requirements rq on rq.org_id=a.org_id and rq.pathway_id=path and rq.version=1 and rq.evidence_type='assessment' and rq.instrument_ref=a.product_id where a.org_id=p_org and a.completed_at<=now();
  insert into inner_compass.passport_evidence(org_id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at,submitted_by)
   select p_org,o.person_id,path,1,'75000000-0000-4000-8000-000000000014','observation',o.id::text,o.observed_at,auth.uid() from inner_compass.competency_observations o where o.org_id=p_org and o.validation_state='validated' and o.observed_at<=now();
  insert into inner_compass.passport_evidence(org_id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at,submitted_by)
   select p_org,e.person_id,path,1,'75000000-0000-4000-8000-000000000019','contribution',e.id::text,e.observed_at,auth.uid() from inner_compass.talent_management_evidence e where e.org_id=p_org and e.domain='contribution' and e.validation_state='validated' and e.status in ('completed','closed') and e.observed_at<=now();
  insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'passport_transport_link',jsonb_build_object('actor',auth.uid(),'pathway',path,'approval',p_payload->>'confirm'));
  return jsonb_build_object('ok',true,'pathway_id',path);
 end if;
 if p_action='read' then return jsonb_build_object('asOf',now(),
 'people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'employee_ref',p.employee_ref,'team',p.career->>'department','role',p.career->>'position') order by p.display_name) from inner_compass.people p where p.org_id=p_org and p.id=any(people)),'[]'::jsonb),
 'pathways',coalesce((select jsonb_agg(to_jsonb(p)-'approved_by') from inner_compass.curriculum_pathways p where p.org_id=p_org and exists(select 1 from inner_compass.curriculum_assignments a where a.org_id=p_org and a.person_id=any(people) and a.pathway_id=p.id and a.version=p.version)),'[]'::jsonb),
 'assignments',coalesce((select jsonb_agg(to_jsonb(a)-'assigned_by') from inner_compass.curriculum_assignments a where a.org_id=p_org and a.person_id=any(people)),'[]'::jsonb),
 'requirements',coalesce((select jsonb_agg(to_jsonb(rq)) from inner_compass.curriculum_requirements rq where rq.org_id=p_org and exists(select 1 from inner_compass.curriculum_assignments a where a.org_id=p_org and a.person_id=any(people) and a.pathway_id=rq.pathway_id and a.version=rq.version)),'[]'::jsonb),
 'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'org_id',e.org_id,'person_id',e.person_id,'pathway_id',e.pathway_id,'version',e.version,'requirement_id',e.requirement_id,'source_kind',e.source_kind,'source_ref',case when scope='hr' or e.submitted_by=auth.uid() then e.source_ref end,'note',case when scope='hr' or e.submitted_by=auth.uid() then e.note end,'observed_at',e.observed_at,'validation_state',case when e.validation_state='validated' and e.source_kind<>'manual' and inner_compass.passport_source(e.org_id,e.person_id,rq.evidence_type,rq.instrument_ref,e.source_kind,e.source_ref) is distinct from e.observed_at then 'rejected' else e.validation_state end,'own',e.submitted_by=auth.uid())) from inner_compass.passport_evidence e join inner_compass.curriculum_requirements rq on (rq.org_id,rq.pathway_id,rq.version,rq.id)=(e.org_id,e.pathway_id,e.version,e.requirement_id) where e.org_id=p_org and e.person_id=any(people)),'[]'::jsonb),
 'actions',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'person_id',a.person_id,'pathway_id',a.pathway_id,'version',a.version,'requirement_id',a.requirement_id,'title',a.title,'owner_role',a.owner_role,'owner_label',case when scope='hr' then (select u.email from auth.users u where u.id=a.owner_user) end,'due_date',a.due_date,'status',a.status,'outcome',a.outcome,'own',a.owner_user=auth.uid())) from inner_compass.passport_actions a where a.org_id=p_org and a.person_id=any(people) and (scope='hr' or a.owner_user=auth.uid())),'[]'::jsonb));end if;
 person:=(p_payload->>'person_id')::uuid;
 if person is null or not person=any(people) then raise exception 'Access denied' using errcode='42501';end if;
 if p_action='owners' and scope='hr' then
 return coalesce((select jsonb_agg(jsonb_build_object('id',m.user_id,'role',m.access_role,'name',u.email) order by u.email,m.access_role) from inner_compass.user_memberships m join auth.users u on u.id=m.user_id left join inner_compass.account_lifecycle l on l.org_id=m.org_id and l.user_id=m.user_id where m.org_id=p_org and m.active and coalesce(l.state,'active')='active' and (m.access_role='hr_admin' or exists(select 1 from inner_compass.candidate_access c where c.org_id=m.org_id and c.user_id=m.user_id and c.access_role=m.access_role and c.person_id=person))), '[]'::jsonb);
 end if;
 if p_action in ('validate','reject') then
  if scope<>'hr' then raise exception 'HR validation required' using errcode='42501';end if;
  select * into ev from inner_compass.passport_evidence where org_id=p_org and person_id=person and id=(p_payload->>'id')::uuid for update;
  if not found or ev.validation_state<>'pending' then raise exception 'Pending evidence required';end if;
  select * into r from inner_compass.curriculum_requirements where (org_id,pathway_id,version,id)=(p_org,ev.pathway_id,ev.version,ev.requirement_id);
  if p_action='validate' then
   if not exists(select 1 from inner_compass.curriculum_pathways p where (p.org_id,p.id,p.version)=(p_org,ev.pathway_id,ev.version) and p.status='approved') then raise exception 'Approved pathway required';end if;
   if ev.source_kind='manual' and r.evidence_type in ('assessment','observation','contribution') then raise exception 'Link a matching validated source first';end if;
   if ev.source_kind<>'manual' and inner_compass.passport_source(p_org,person,r.evidence_type,r.instrument_ref,ev.source_kind,ev.source_ref) is distinct from ev.observed_at then raise exception 'Source is missing, changed or not validated';end if;
  end if;
  update inner_compass.passport_evidence set validation_state=case when p_action='validate' then 'validated' else 'rejected' end,validated_by=auth.uid(),validated_at=now() where org_id=p_org and id=ev.id;
  record_id:=ev.id;
 elsif p_action='action_update' then
  select * into ac from inner_compass.passport_actions where org_id=p_org and person_id=person and id=(p_payload->>'id')::uuid for update;
  if not found or (scope<>'hr' and (ac.owner_user<>auth.uid() or not ac.owner_role=any(roles))) then raise exception 'Access denied' using errcode='42501';end if;
  state:=p_payload->>'status';
  if not ((ac.status='open' and state='in_progress') or (ac.status in ('open','in_progress') and state='completed') or (ac.status='completed' and state='closed' and scope='hr')) then raise exception 'Invalid action transition';end if;
  if state in ('completed','closed') and length(trim(coalesce(p_payload->>'outcome',ac.outcome,'')))=0 then raise exception 'Outcome required';end if;
  update inner_compass.passport_actions set status=state,outcome=coalesce(p_payload->>'outcome',outcome),updated_at=now() where org_id=p_org and id=ac.id;record_id:=ac.id;
 else
  path:=(p_payload->>'pathway_id')::uuid;ver:=(p_payload->>'version')::int;req:=(p_payload->>'requirement_id')::uuid;
  select r0.* into r from inner_compass.curriculum_requirements r0 join inner_compass.curriculum_pathways p on (p.org_id,p.id,p.version)=(r0.org_id,r0.pathway_id,r0.version) join inner_compass.curriculum_assignments a on (a.org_id,a.pathway_id,a.version)=(r0.org_id,r0.pathway_id,r0.version) where r0.org_id=p_org and a.person_id=person and r0.pathway_id=path and r0.version=ver and r0.id=req and p.status='approved';
  if not found then raise exception 'Approved assigned requirement required';end if;
  if p_action='sources' and scope='hr' then
   return coalesce((select jsonb_agg(to_jsonb(s)) from (
    select 'assessment' kind,assignment_id::text ref,product_id||' · '||version label,completed_at observed_at from inner_compass.results where org_id=p_org and person_id=person and r.evidence_type='assessment' and (nullif(r.instrument_ref,'') is null or product_id=r.instrument_ref)
    union all select 'observation',id::text,source_system||' · '||source_ref,observed_at from inner_compass.competency_observations where org_id=p_org and person_id=person and r.evidence_type='observation' and validation_state='validated' and (nullif(r.instrument_ref,'') is null or competency_id::text=r.instrument_ref)
    union all select 'contribution',id::text,title,observed_at from inner_compass.talent_management_evidence where org_id=p_org and person_id=person and r.evidence_type='contribution' and domain='contribution' and validation_state='validated' and status in ('completed','closed') and (nullif(r.instrument_ref,'') is null or track_ref=r.instrument_ref)
   ) s),'[]'::jsonb);
  elsif p_action='submit' then
   if scope<>'hr' and r.evidence_type='management_review' then raise exception 'HR review required' using errcode='42501';end if;
   kind:=coalesce(p_payload->>'source_kind','manual');ref:=trim(p_payload->>'source_ref');
   if kind='manual' then t:=(p_payload->>'observed_at')::timestamptz;else
    if scope<>'hr' then raise exception 'HR source linking required' using errcode='42501';end if;
    t:=inner_compass.passport_source(p_org,person,r.evidence_type,r.instrument_ref,kind,ref);
   end if;
   if t is null or t>now() then raise exception 'Valid source/date required';end if;
   insert into inner_compass.passport_evidence(org_id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at,note,submitted_by) values(p_org,person,path,ver,req,kind,ref,t,coalesce(p_payload->>'note',''),auth.uid()) on conflict(org_id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at) do nothing returning passport_evidence.id into record_id;
   if record_id is null then select e.id into record_id from inner_compass.passport_evidence e where e.org_id=p_org and e.person_id=person and e.pathway_id=path and e.version=ver and e.requirement_id=req and e.source_kind=kind and e.source_ref=ref and e.observed_at=t;end if;
  elsif p_action='action_create' and scope='hr' then
   owner:=(p_payload->>'owner_user')::uuid;role_name:=p_payload->>'owner_role';
   if not exists(select 1 from inner_compass.user_memberships m left join inner_compass.account_lifecycle l on l.org_id=m.org_id and l.user_id=m.user_id where m.org_id=p_org and m.user_id=owner and m.active and coalesce(l.state,'active')='active' and m.access_role=role_name and (role_name='hr_admin' or exists(select 1 from inner_compass.candidate_access c where c.org_id=p_org and c.person_id=person and c.user_id=owner and c.access_role=role_name))) then raise exception 'Explicit active owner access required' using errcode='42501';end if;
   insert into inner_compass.passport_actions(org_id,person_id,pathway_id,version,requirement_id,title,owner_user,owner_role,due_date,created_by) values(p_org,person,path,ver,req,trim(p_payload->>'title'),owner,role_name,(p_payload->>'due_date')::date,auth.uid()) returning passport_actions.id into record_id;
  else raise exception 'Unsupported action';end if;
 end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'passport_'||p_action,jsonb_build_object('id',record_id,'actor',auth.uid(),'person_id',person));
 return jsonb_build_object('id',record_id,'ok',true);
end $function$;
-- Disable new write guards; retain new metadata and all result history.
drop trigger if exists assessment_competency_owner_guard on inner_compass.competency_assessment_mappings;
drop index if exists inner_compass.assessment_result_completion_identity;
notify pgrst,'reload schema';
commit;