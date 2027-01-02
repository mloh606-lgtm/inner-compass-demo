-- R15.44 shared reusable group register. Uses the existing organisation/HR/MFA gate.
create table inner_compass.talent_groups (
 org_id uuid not null references inner_compass.organisations(id), id uuid not null default gen_random_uuid(),
 name text not null check(length(trim(name)) between 1 and 120), category text not null check(length(trim(category)) between 1 and 80),
 description text not null default '' check(length(description)<=1000), created_at timestamptz not null default now(),
 created_by uuid, updated_by uuid, updated_at timestamptz not null default now(), revision bigint not null default 1,
 closed_at timestamptz, closed_by uuid, close_reason text, primary key(org_id,id),
 check((closed_at is null and close_reason is null) or (closed_at is not null and coalesce(length(trim(close_reason)),0)>0))
);
create unique index talent_groups_name_unique on inner_compass.talent_groups(org_id,lower(trim(name)));
create table inner_compass.talent_group_memberships (
 org_id uuid not null, id uuid not null default gen_random_uuid(), group_id uuid not null, person_id uuid not null,
 from_date date not null, to_date date, admission_reason text not null check(length(trim(admission_reason)) between 1 and 2000),
 end_reason text, admitted_by uuid, ended_by uuid, updated_by uuid, created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), revision bigint not null default 1,
 primary key(org_id,id), foreign key(org_id,group_id) references inner_compass.talent_groups(org_id,id),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id),
 check((to_date is null and end_reason is null) or (to_date>=from_date and coalesce(length(trim(end_reason)),0) between 1 and 2000))
);
create unique index talent_group_one_active on inner_compass.talent_group_memberships(org_id,group_id,person_id) where to_date is null;
create index talent_group_member_person on inner_compass.talent_group_memberships(org_id,person_id,group_id);
alter table inner_compass.talent_groups enable row level security;
alter table inner_compass.talent_group_memberships enable row level security;
revoke all on inner_compass.talent_groups,inner_compass.talent_group_memberships from public,anon,authenticated;
create function inner_compass.r1544_groups(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); g inner_compass.talent_groups%rowtype; m inner_compass.talent_group_memberships%rowtype;
 gid uuid; members uuid[]; pid uuid; v_from date; v_to date; reason text; n int; expected bigint;
 today date:=(now() at time zone 'Asia/Kuala_Lumpur')::date; before_row jsonb; records jsonb; batch uuid;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() x where x.org_id=p_org and x.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501';end if;
 perform inner_compass.r03_management(p_org,'read','{}');
 if p_action='read' then
  return jsonb_build_object('org_id',p_org,'groups',(select coalesce(jsonb_agg(to_jsonb(x) order by x.name),'[]') from inner_compass.talent_groups x where x.org_id=p_org),
  'memberships',(select coalesce(jsonb_agg(to_jsonb(x) order by x.from_date desc,x.created_at desc),'[]') from inner_compass.talent_group_memberships x where x.org_id=p_org));
 end if;
 if p_action='create' then
  insert into inner_compass.talent_groups(org_id,name,category,description,created_by,updated_by)
  values(p_org,trim(p_payload->>'name'),trim(p_payload->>'category'),coalesce(trim(p_payload->>'description'),''),u,u) returning * into g;
  gid:=g.id;
 else
  gid:=(p_payload->>'group_id')::uuid; expected:=(p_payload->>'revision')::bigint;
  select * into g from inner_compass.talent_groups where org_id=p_org and id=gid for update;
  if not found or expected is distinct from g.revision then raise exception 'Group changed or unavailable. Refresh and try again';end if;
  before_row:=to_jsonb(g);
  if p_action='edit' then
   update inner_compass.talent_groups set name=trim(p_payload->>'name'),category=trim(p_payload->>'category'),description=coalesce(trim(p_payload->>'description'),'') where org_id=p_org and id=gid;
  elsif p_action='close' then
   reason:=trim(p_payload->>'reason');if g.closed_at is not null or coalesce(length(reason),0) not between 1 and 2000 then raise exception 'Open group and closing reason required';end if;
   update inner_compass.talent_group_memberships set to_date=today,end_reason=reason,ended_by=u,updated_by=u,updated_at=now(),revision=revision+1 where org_id=p_org and group_id=gid and to_date is null;
   update inner_compass.talent_groups set closed_at=now(),closed_by=u,close_reason=reason where org_id=p_org and id=gid;
  elsif p_action in ('admit','end','assign') then
   if g.closed_at is not null then raise exception 'Group is closed';end if;
   if jsonb_typeof(p_payload->'person_ids') is distinct from 'array' or jsonb_array_length(p_payload->'person_ids') not between 1 and 1000 then raise exception 'Select 1–1000 people';end if;
   select array_agg(distinct value::uuid) into members from jsonb_array_elements_text(p_payload->'person_ids');
   if exists(select 1 from unnest(members) x where not exists(select 1 from inner_compass.people p where p.org_id=p_org and p.id=x)) then raise exception 'Person unavailable in organisation';end if;
   if p_action='admit' then
    v_from:=(p_payload->>'date')::date;reason:=trim(p_payload->>'reason');
    if v_from is null or v_from>today or coalesce(length(reason),0) not between 1 and 2000 then raise exception 'Valid admission date and reason required';end if;
    if exists(select 1 from inner_compass.talent_group_memberships x where x.org_id=p_org and x.group_id=gid and x.person_id=any(members) and (x.to_date is null or x.to_date>v_from)) then raise exception 'Membership already active or overlaps a previous period';end if;
    insert into inner_compass.talent_group_memberships(org_id,group_id,person_id,from_date,admission_reason,admitted_by,updated_by)
    select p_org,gid,x,v_from,reason,u,u from unnest(members) x;
   elsif p_action='end' then
    v_to:=(p_payload->>'date')::date;reason:=trim(p_payload->>'reason');
    if v_to is null or v_to>today or coalesce(length(reason),0) not between 1 and 2000 then raise exception 'Valid end date and reason required';end if;
    if exists(select 1 from unnest(members) x where not exists(select 1 from inner_compass.talent_group_memberships a where a.org_id=p_org and a.group_id=gid and a.person_id=x and a.to_date is null and a.from_date<=v_to)) then raise exception 'Active membership or date invalid';end if;
    update inner_compass.talent_group_memberships set to_date=v_to,end_reason=reason,ended_by=u,updated_by=u,updated_at=now(),revision=revision+1 where org_id=p_org and group_id=gid and person_id=any(members) and to_date is null;
   else
    if exists(select 1 from unnest(members) x where not exists(select 1 from inner_compass.talent_group_memberships a where a.org_id=p_org and a.group_id=gid and a.person_id=x and a.to_date is null)) then raise exception 'Selected people must be current members';end if;
    if coalesce(length(trim(p_payload->>'title')),0) not between 1 and 240 or coalesce(length(trim(p_payload->>'owner')),0) not between 1 and 160 or coalesce(length(trim(p_payload->>'outcome')),0) not between 1 and 2000 or coalesce(p_payload->>'domain','') not in ('development','progression','risk','contribution') or nullif(p_payload->>'review_date','') is null then raise exception 'Complete the action details';end if;
    batch:=(p_payload->>'batch_id')::uuid;if batch is null then raise exception 'Batch ID required';end if;
    select jsonb_agg(jsonb_build_object('kind','evidence','person_id',x,'domain',p_payload->>'domain','track_ref','trm:group:'||gid::text||':'||batch::text||':'||x::text,'title',trim(p_payload->>'title'),'status','open','owner',trim(p_payload->>'owner'),'review_date',p_payload->>'review_date','observed_at',p_payload->>'observed_at','source_system','Inner Compass TRM','source_ref',batch::text||':'||x::text,'outcome',trim(p_payload->>'outcome'))) into records from unnest(members) x;
    perform inner_compass.r03_management(p_org,'import',jsonb_build_object('schema','ic.talent.exchange.v2','org_id',p_org,'records',records));
   end if;
  elsif p_action='correct' then
   select * into m from inner_compass.talent_group_memberships where org_id=p_org and group_id=gid and id=(p_payload->>'membership_id')::uuid for update;
   if not found or m.revision is distinct from (p_payload->>'membership_revision')::bigint then raise exception 'Membership changed. Refresh and try again';end if;
   reason:=trim(p_payload->>'correction_reason');v_from:=(p_payload->>'from_date')::date;v_to:=(p_payload->>'to_date')::date;
   if coalesce(length(reason),0) not between 1 and 2000 or v_from is null or v_from>today or (m.to_date is null)<>(v_to is null) or (v_to is not null and (v_to<v_from or v_to>today)) then raise exception 'Valid dates and correction reason required';end if;
   if exists(select 1 from inner_compass.talent_group_memberships x where x.org_id=p_org and x.group_id=gid and x.person_id=m.person_id and x.id<>m.id and (x.to_date is null or x.to_date>v_from) and (v_to is null or x.from_date<v_to)) then raise exception 'Membership periods overlap';end if;
   before_row:=to_jsonb(m);
   update inner_compass.talent_group_memberships set from_date=v_from,to_date=v_to,admission_reason=trim(p_payload->>'admission_reason'),end_reason=case when v_to is null then null else trim(p_payload->>'end_reason') end,updated_by=u,updated_at=now(),revision=revision+1 where org_id=p_org and id=m.id;
  else raise exception 'Unsupported group action';end if;
  update inner_compass.talent_groups set updated_by=u,updated_at=now(),revision=revision+1 where org_id=p_org and id=gid;
 end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r1544_group_'||p_action,jsonb_build_object('actor',u,'group_id',gid,'prior',before_row,'person_ids',members,'payload',p_payload));
 return jsonb_build_object('ok',true,'org_id',p_org,'group_id',gid);
end $$;
revoke all on function inner_compass.r1544_groups(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.r1544_groups(uuid,text,jsonb) to authenticated;
create function public.ic_r1544_groups(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select inner_compass.r1544_groups(p_org,p_action,p_payload)$$;
revoke all on function public.ic_r1544_groups(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_r1544_groups(uuid,text,jsonb) to authenticated;
