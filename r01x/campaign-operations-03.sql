-- Increment 03: preserve existing review governance; assessment cohorts close on assignment evidence, not mandatory HR decisions.
-- Apply after 02B/02C. This changes no historical scores or records.
begin;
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
  insert into inner_compass.campaign_reviews(org_id,campaign_id,kind,start_date,due_date,criteria,target_ref,created_by) values(p_org,cid,k,(p_payload->>'start_date')::date,(p_payload->>'due_date')::date,case when k='assessment' then coalesce(nullif(trim(p_payload->>'criteria'),''),'Assessment completion and original results') else trim(p_payload->>'criteria') end,target,actor);
  -- Reuse the existing assigned cohort without changing assessments.
  insert into inner_compass.campaign_review_members(org_id,campaign_id,person_id,enrolled_by)
   select distinct p_org,cid,a.person_id,actor from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.status<>'cancelled' on conflict do nothing;
  get diagnostics n=row_count;
 elsif p_action='detail' then
  if not exists(select 1 from inner_compass.campaigns c where c.org_id=p_org and c.id=cid) then raise exception 'Campaign not found' using errcode='42501';end if;
  return jsonb_build_object('org_id',p_org,'campaign_id',cid,'review',(select to_jsonb(x) from inner_compass.campaign_reviews x where x.org_id=p_org and x.campaign_id=cid),
   'members',coalesce((select jsonb_agg(to_jsonb(m)||jsonb_build_object('name',p.display_name,'role',p.career->>'position','team',p.career->>'department','calibrated_by_label',(select u.email from auth.users u where u.id=m.calibrated_by),'decided_by_label',(select u.email from auth.users u where u.id=m.decided_by),'completed_by_label',(select u.email from auth.users u where u.id=m.completed_by)) order by p.display_name,p.id) from inner_compass.campaign_review_members m join inner_compass.people p on (p.org_id,p.id)=(m.org_id,m.person_id) where m.org_id=p_org and m.campaign_id=cid),'[]'::jsonb),
   'assignments',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'person_id',a.person_id,'name',p.display_name,'product',pr.name,'product_id',a.product_id,'status',a.status,'due_date',a.due_date,'result_available',exists(select 1 from inner_compass.results rs where rs.org_id=p_org and rs.assignment_id=a.id),'completed_at',(select rs.completed_at from inner_compass.results rs where rs.org_id=p_org and rs.assignment_id=a.id),'version',(select rs.version from inner_compass.results rs where rs.org_id=p_org and rs.assignment_id=a.id)) order by p.display_name,pr.name,a.id) from inner_compass.assignments a join inner_compass.people p on (p.org_id,p.id)=(a.org_id,a.person_id) join inner_compass.products pr on pr.id=a.product_id where a.org_id=p_org and a.campaign_id=cid),'[]'::jsonb));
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
   if r.stage<>'open' or not exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid) then raise exception 'Open campaign with an enrolled cohort required';end if;
   if r.kind='assessment' then
    if exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and (m.action_state='open' or m.state='calibrated')) then raise exception 'Resolve existing recorded reviews and follow-ups before closing';end if;
    if exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and not exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.person_id=m.person_id)) then raise exception 'Every enrolled candidate needs an assessment assignment before closing';end if;
    if exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.status='completed' and not exists(select 1 from inner_compass.results rs where rs.org_id=a.org_id and rs.assignment_id=a.id and rs.person_id=a.person_id and rs.product_id=a.product_id)) then raise exception 'Completed assignments must have original result evidence';end if;
   elsif exists(select 1 from inner_compass.campaign_review_members m where m.org_id=p_org and m.campaign_id=cid and (m.state<>'decided' or m.action_state='open')) then raise exception 'Record all decisions and complete follow-ups before closing';end if;
   if exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.campaign_id=cid and a.status in ('assigned','in_progress')) then raise exception 'Outstanding assessment assignments must be resolved in Campaigns';end if;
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
notify pgrst,'reload schema';
commit;
