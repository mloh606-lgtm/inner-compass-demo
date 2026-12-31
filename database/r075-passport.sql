-- R07.5–7.7. Private evidence/action records, no direct client table grants.
create table inner_compass.passport_evidence(
 org_id uuid not null, id uuid not null default gen_random_uuid(), person_id uuid not null,
 pathway_id uuid not null, version integer not null, requirement_id uuid not null,
 source_kind text not null check(source_kind in ('manual','assessment','observation','contribution')),
 source_ref text not null check(length(trim(source_ref)) between 1 and 240),
 observed_at timestamptz not null, note text not null default '' check(length(note)<=2000),
 validation_state text not null default 'pending' check(validation_state in ('pending','validated','rejected')),
 submitted_by uuid not null, submitted_at timestamptz not null default now(),
 validated_by uuid, validated_at timestamptz,
 primary key(org_id,id),
 foreign key(org_id,person_id,pathway_id,version) references inner_compass.curriculum_assignments(org_id,person_id,pathway_id,version),
 foreign key(org_id,pathway_id,version,requirement_id) references inner_compass.curriculum_requirements(org_id,pathway_id,version,id),
 check((validation_state='pending' and validated_by is null and validated_at is null) or (validation_state<>'pending' and validated_by is not null and validated_at is not null))
);
create table inner_compass.passport_actions(
 org_id uuid not null,id uuid not null default gen_random_uuid(),person_id uuid not null,
 pathway_id uuid not null,version integer not null, requirement_id uuid not null,
 title text not null check(length(trim(title)) between 1 and 240),owner_user uuid not null,owner_role text not null check(owner_role in ('hr_admin','employee','assessor','coach')),
 due_date date not null,status text not null default 'open' check(status in ('open','in_progress','completed','closed')),
 outcome text not null default '' check(length(outcome)<=2000), created_by uuid not null,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 primary key(org_id,id),foreign key(org_id,person_id,pathway_id,version) references inner_compass.curriculum_assignments(org_id,person_id,pathway_id,version),
 foreign key(org_id,pathway_id,version,requirement_id) references inner_compass.curriculum_requirements(org_id,pathway_id,version,id)
);
create unique index passport_evidence_source_once on inner_compass.passport_evidence(org_id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at);
create index passport_evidence_person on inner_compass.passport_evidence(org_id,person_id,pathway_id,version,requirement_id);
create index passport_action_owner on inner_compass.passport_actions(org_id,owner_user,status);
alter table inner_compass.passport_evidence enable row level security;
alter table inner_compass.passport_actions enable row level security;
revoke all on inner_compass.passport_evidence,inner_compass.passport_actions from public,anon,authenticated;
-- An explicit source must belong to this exact organisation/person, match the requirement,
-- and be current and validated where the existing source has its own validation state.
create function inner_compass.passport_source(p_org uuid,p_person uuid,p_type text,p_instrument text,p_kind text,p_ref text)
returns timestamptz language plpgsql stable security definer set search_path='' as $$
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
end $$;
revoke all on function inner_compass.passport_source(uuid,uuid,text,text,text,text) from public,anon,authenticated;
create function public.ic_r075_passport(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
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
end $$;
revoke all on function public.ic_r075_passport(uuid,text,jsonb) from public,anon,service_role;
grant execute on function public.ic_r075_passport(uuid,text,jsonb) to authenticated;
