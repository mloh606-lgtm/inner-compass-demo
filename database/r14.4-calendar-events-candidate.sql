-- R14.4 candidate: additive native scheduling. Do not apply to production before acceptance.
begin;
create table inner_compass.calendar_events (
 org_id uuid not null references inner_compass.organisations(id),
 id uuid not null,
 person_id uuid,
 campaign_id uuid,
 origin_kind text not null default 'calendar' check(origin_kind in ('calendar','relationship','campaign','assessment','coaching','passport','management')),
 assignment_id uuid, passport_action_id uuid, management_evidence_id uuid,
 title text not null check(length(btrim(title)) between 1 and 240),
 category text not null check(category in ('assessment','development','progression','contribution','risk','passport','campaign','distinction')),
 start_at timestamptz not null,
 end_at timestamptz not null,
 owner_label text check(length(owner_label)<=200),
 location_label text check(length(location_label)<=240),
 status text not null default 'scheduled' check(status in ('scheduled','completed','cancelled')),
 revision bigint not null default 1 check(revision>0),
 created_by uuid not null, created_at timestamptz not null default now(),
 updated_by uuid not null, updated_at timestamptz not null default now(),
 cancellation_reason text,
 primary key(org_id,id),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id),
 foreign key(org_id,campaign_id) references inner_compass.campaigns(org_id,id),
 foreign key(org_id,assignment_id) references inner_compass.assignments(org_id,id),
 foreign key(org_id,passport_action_id) references inner_compass.passport_actions(org_id,id),
 foreign key(org_id,management_evidence_id) references inner_compass.talent_management_evidence(org_id,id),
 check((origin_kind in ('assessment','coaching'))=(assignment_id is not null)),
 check((origin_kind='passport')=(passport_action_id is not null)),
 check((origin_kind='management')=(management_evidence_id is not null)),
 check(origin_kind in ('calendar','campaign') or person_id is not null),
 check(origin_kind<>'campaign' or campaign_id is not null),
 check(end_at>start_at and end_at<=start_at+interval '31 days'),
 check(category<>'campaign' or campaign_id is not null),
 check((status='cancelled')=(nullif(btrim(cancellation_reason),'') is not null))
);
create index calendar_events_org_start on inner_compass.calendar_events(org_id,start_at);
create index calendar_events_org_person on inner_compass.calendar_events(org_id,person_id);
create index calendar_events_org_campaign on inner_compass.calendar_events(org_id,campaign_id);
alter table inner_compass.calendar_events enable row level security;
revoke all on inner_compass.calendar_events from public,anon,authenticated;

-- Security-definer is private, uses the existing MFA/live-session/HR and synthetic-isolation gate.
-- No direct table grants; public wrapper is security invoker.
create function inner_compass.r14_calendar(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); v_id uuid; v_person uuid; v_campaign uuid; v_title text; v_category text;
 v_kind text; v_assignment uuid; v_passport uuid; v_evidence uuid;
 v_start timestamptz; v_end timestamptz; v_owner text; v_location text; v_revision bigint; v_reason text;
 rec inner_compass.calendar_events%rowtype; old_rec inner_compass.calendar_events%rowtype;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then
  raise exception 'Access denied' using errcode='42501';
 end if;
 perform inner_compass.r03_management(p_org,'read','{}'::jsonb);
 if p_action='read' then
  return jsonb_build_object('org_id',p_org,'events',(select coalesce(jsonb_agg(to_jsonb(e) order by e.start_at,e.id),'[]'::jsonb) from inner_compass.calendar_events e where e.org_id=p_org),
   'history',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'org_id',a.org_id,'event_id',a.details->>'event_id','action',replace(a.event_type,'r14_calendar_',''),'status',a.details->>'status','occurred_at',a.occurred_at) order by a.occurred_at,a.id),'[]'::jsonb)
   from inner_compass.audit_events a join inner_compass.calendar_events e on e.org_id=a.org_id and e.id::text=a.details->>'event_id'
   where a.org_id=p_org and a.event_type in ('r14_calendar_create','r14_calendar_update','r14_calendar_complete','r14_calendar_cancel')));
 end if;
 if p_action is null or p_action not in ('create','update','cancel','complete') or jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Unsupported calendar operation'; end if;
 v_id:=(p_payload->>'id')::uuid;
 if v_id is null then raise exception 'Event ID required'; end if;
 if p_action in ('create','update') then
  v_person:=nullif(p_payload->>'person_id','')::uuid;
  v_campaign:=nullif(p_payload->>'campaign_id','')::uuid;
  v_title:=btrim(p_payload->>'title');
  v_category:=p_payload->>'category';
  v_kind:=coalesce(p_payload->>'origin_kind','calendar');
  v_assignment:=nullif(p_payload->>'assignment_id','')::uuid;
  v_passport:=nullif(p_payload->>'passport_action_id','')::uuid;
  v_evidence:=nullif(p_payload->>'management_evidence_id','')::uuid;
  if v_kind not in ('calendar','relationship','campaign','assessment','coaching','passport','management') then raise exception 'Invalid origin';end if;
  if (v_kind in ('assessment','coaching')) is distinct from (v_assignment is not null) or (v_kind='passport') is distinct from (v_passport is not null) or (v_kind='management') is distinct from (v_evidence is not null) then raise exception 'Invalid source link';end if;
  if v_kind not in ('calendar','campaign') and v_person is null then raise exception 'Originating person required';end if;
  if v_kind='campaign' and (v_campaign is null or v_category is distinct from 'campaign') then raise exception 'Originating campaign required';end if;
  if v_kind='relationship' and v_category is distinct from 'progression' then raise exception 'Invalid relationship category';end if;
  if v_kind='assessment' and v_category is distinct from 'assessment' then raise exception 'Invalid assessment category';end if;
  if v_kind='coaching' and v_category is distinct from 'development' then raise exception 'Invalid coaching category';end if;
  if v_assignment is not null and not exists(select 1 from inner_compass.assignments a where a.org_id=p_org and a.id=v_assignment and a.person_id=v_person and (v_kind<>'coaching' or a.product_id='vorse') and (v_campaign is null or a.campaign_id=v_campaign) and (p_action='update' or (v_kind='coaching' and a.status<>'cancelled') or (v_kind='assessment' and a.status in ('assigned','in_progress')))) then raise exception 'Assignment unavailable or source mismatch';end if;
  if v_passport is not null and (v_category is distinct from 'passport' or not exists(select 1 from inner_compass.passport_actions a where a.org_id=p_org and a.id=v_passport and a.person_id=v_person and (p_action='update' or a.status in ('open','in_progress')))) then raise exception 'Passport action unavailable';end if;
  if v_evidence is not null and not exists(select 1 from inner_compass.talent_management_evidence e where e.org_id=p_org and e.id=v_evidence and e.person_id=v_person and e.domain=v_category and e.validation_state='validated' and (p_action='update' or e.status in ('open','in_progress','planned','assigned'))) then raise exception 'Relationship evidence unavailable';end if;

  if v_title is null or length(v_title) not between 1 and 240 or v_category is null or v_category not in ('assessment','development','progression','contribution','risk','passport','campaign','distinction') then raise exception 'Invalid title or category'; end if;
  if v_category='campaign' and v_campaign is null then raise exception 'Select a campaign'; end if;
  if v_person is not null and not exists(select 1 from inner_compass.people where org_id=p_org and id=v_person) then raise exception 'Person unavailable'; end if;
  if v_campaign is not null and not exists(select 1 from inner_compass.campaigns where org_id=p_org and id=v_campaign) then raise exception 'Campaign unavailable'; end if;
  if coalesce(p_payload->>'start_at','') !~ '(Z|[+-][0-9]{2}:[0-9]{2})$' or coalesce(p_payload->>'end_at','') !~ '(Z|[+-][0-9]{2}:[0-9]{2})$' then raise exception 'Explicit time zone required'; end if;
  v_start:=(p_payload->>'start_at')::timestamptz;v_end:=(p_payload->>'end_at')::timestamptz;
  if not isfinite(v_start) or not isfinite(v_end) or v_end<=v_start or v_end>v_start+interval '31 days' then raise exception 'Invalid appointment interval';end if;
  v_owner:=nullif(btrim(p_payload->>'owner_label'),'');v_location:=nullif(btrim(p_payload->>'location_label'),'');
  if length(v_owner)>200 or length(v_location)>240 then raise exception 'Owner or location too long';end if;
 end if;
 if p_action='create' then
  insert into inner_compass.calendar_events(org_id,id,person_id,campaign_id,origin_kind,assignment_id,passport_action_id,management_evidence_id,title,category,start_at,end_at,owner_label,location_label,created_by,updated_by)
   values(p_org,v_id,v_person,v_campaign,v_kind,v_assignment,v_passport,v_evidence,v_title,v_category,v_start,v_end,v_owner,v_location,u,u)
   on conflict(org_id,id) do nothing returning * into rec;
  if not found then
   select * into rec from inner_compass.calendar_events where org_id=p_org and id=v_id;
   if rec.created_by=u and rec.revision=1 and rec.status='scheduled' and rec.person_id is not distinct from v_person and rec.campaign_id is not distinct from v_campaign and rec.origin_kind=v_kind and rec.assignment_id is not distinct from v_assignment and rec.passport_action_id is not distinct from v_passport and rec.management_evidence_id is not distinct from v_evidence and rec.title=v_title and rec.category=v_category and rec.start_at=v_start and rec.end_at=v_end and rec.owner_label is not distinct from v_owner and rec.location_label is not distinct from v_location then
    return jsonb_build_object('ok',true,'org_id',p_org,'event',to_jsonb(rec),'duplicate',true);
   end if;
   raise exception 'Event ID already used';
  end if;
 else
  v_revision:=(p_payload->>'revision')::bigint;
  if v_revision is null or v_revision<1 then raise exception 'Current revision required';end if;
  select * into old_rec from inner_compass.calendar_events where org_id=p_org and id=v_id and revision=v_revision and status='scheduled' for update;
  if not found then raise exception 'Event changed or unavailable; refresh the Calendar' using errcode='40001';end if;
  if p_action='update' then
   if old_rec.origin_kind is distinct from v_kind or old_rec.assignment_id is distinct from v_assignment or old_rec.passport_action_id is distinct from v_passport or old_rec.management_evidence_id is distinct from v_evidence or (v_kind<>'calendar' and (old_rec.person_id is distinct from v_person or old_rec.campaign_id is distinct from v_campaign or old_rec.category is distinct from v_category)) then raise exception 'Originating record cannot be changed';end if;
   update inner_compass.calendar_events set person_id=v_person,campaign_id=v_campaign,title=v_title,category=v_category,start_at=v_start,end_at=v_end,owner_label=v_owner,location_label=v_location,revision=revision+1,updated_by=u,updated_at=now() where org_id=p_org and id=v_id and revision=v_revision returning * into rec;
  elsif p_action='cancel' then
   v_reason:=nullif(btrim(p_payload->>'reason'),'');if v_reason is null or length(v_reason)>1000 then raise exception 'Cancellation reason required';end if;
   update inner_compass.calendar_events set status='cancelled',cancellation_reason=v_reason,revision=revision+1,updated_by=u,updated_at=now() where org_id=p_org and id=v_id and revision=v_revision returning * into rec;
  else
   if old_rec.end_at>now() then raise exception 'Appointment has not ended';end if;
   update inner_compass.calendar_events set status='completed',revision=revision+1,updated_by=u,updated_at=now() where org_id=p_org and id=v_id and revision=v_revision returning * into rec;
  end if;
  if not found then raise exception 'Event changed; refresh the Calendar' using errcode='40001';end if;
 end if;
 insert into inner_compass.audit_events(org_id,event_type,details)
 values(p_org,'r14_calendar_'||p_action,jsonb_build_object('actor',u,'event_id',v_id,'revision',rec.revision,'status',rec.status,'previous',case when p_action='create' then null else to_jsonb(old_rec) end,'current',to_jsonb(rec)));
 return jsonb_build_object('ok',true,'org_id',p_org,'event',to_jsonb(rec));
end $$;
revoke all on function inner_compass.r14_calendar(uuid,text,jsonb) from public,anon;
grant execute on function inner_compass.r14_calendar(uuid,text,jsonb) to authenticated;
create function public.ic_r14_calendar(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$ select inner_compass.r14_calendar(p_org,p_action,p_payload) $$;
revoke all on function public.ic_r14_calendar(uuid,text,jsonb) from public,anon;
grant execute on function public.ic_r14_calendar(uuid,text,jsonb) to authenticated;
commit;
