-- Increment 11C: formal admission history and participant register.
create table inner_compass.assessment_cohort_memberships (
 org_id uuid not null, id uuid not null default gen_random_uuid(),
 cohort_id uuid not null, person_id uuid not null,
 admitted_on date not null, admission_reason text not null check(length(btrim(admission_reason)) between 1 and 1000),
 admitted_by uuid not null, admitted_at timestamptz not null default now(),
 ended_on date, end_reason text, ended_by uuid, ended_at timestamptz,
 primary key(org_id,id),
 foreign key(org_id,cohort_id) references inner_compass.assessment_cohorts(org_id,id),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id),
 check (ended_on is null or ended_on>=admitted_on),
 check ((ended_on is null and end_reason is null and ended_by is null and ended_at is null) or (ended_on is not null and length(btrim(end_reason)) between 1 and 1000 and ended_by is not null and ended_at is not null))
);
create unique index assessment_cohort_active_membership on inner_compass.assessment_cohort_memberships(org_id,cohort_id,person_id) where ended_on is null;
create index assessment_cohort_member_person on inner_compass.assessment_cohort_memberships(org_id,person_id);
alter table inner_compass.assessment_cohort_memberships enable row level security;
revoke all on inner_compass.assessment_cohort_memberships from public,anon,authenticated;
create policy assessment_cohort_memberships_rpc_only on inner_compass.assessment_cohort_memberships for all to anon,authenticated using(false) with check(false);
create function inner_compass.cohort_members(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c inner_compass.assessment_cohorts%rowtype; ids uuid[]; d date; why text; n int;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() x where x.org_id=p_org and x.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501'; end if;
 perform inner_compass.r03_management(p_org,'read','{}');
 select * into c from inner_compass.assessment_cohorts where org_id=p_org and id=(p_payload->>'cohort_id')::uuid for update;
 if not found then raise exception 'Cohort unavailable';end if;
 if p_action='read' then return jsonb_build_object('org_id',p_org,'cohort',to_jsonb(c),'memberships',(select coalesce(jsonb_agg(to_jsonb(m)||jsonb_build_object('display_name',p.display_name,'employee_ref',p.employee_ref) order by p.display_name,m.admitted_on),'[]') from inner_compass.assessment_cohort_memberships m join inner_compass.people p on p.org_id=m.org_id and p.id=m.person_id where m.org_id=p_org and m.cohort_id=c.id),'people',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'display_name',p.display_name,'employee_ref',p.employee_ref) order by p.display_name),'[]') from inner_compass.people p where p.org_id=p_org));end if;
 if c.state='closed' or c.revision is distinct from (p_payload->>'revision')::bigint then raise exception 'Cohort closed or changed; refresh';end if;
 if jsonb_typeof(p_payload->'person_ids') is distinct from 'array' or jsonb_array_length(p_payload->'person_ids') not between 1 and 1000 then raise exception 'Select 1–1000 people';end if;
 select array_agg(distinct value::uuid) into ids from jsonb_array_elements_text(p_payload->'person_ids');
 if exists(select 1 from unnest(ids) i where i is null or not exists(select 1 from inner_compass.people p where p.org_id=p_org and p.id=i)) then raise exception 'Person unavailable in organisation';end if;
 d:=(p_payload->>'date')::date;why:=btrim(p_payload->>'reason');
 if d is null or d>(now() at time zone 'Asia/Kuala_Lumpur')::date or coalesce(length(why),0) not between 1 and 1000 then raise exception 'Valid date and reason required';end if;
 if p_action='admit' then
  if exists(select 1 from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.person_id=any(ids) and (m.ended_on is null or m.ended_on>d)) then raise exception 'Membership already active or overlaps prior period';end if;
  insert into inner_compass.assessment_cohort_memberships(org_id,cohort_id,person_id,admitted_on,admission_reason,admitted_by) select p_org,c.id,i,d,why,u from unnest(ids) i;
 elsif p_action='end' then
  if exists(select 1 from unnest(ids) i where not exists(select 1 from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.person_id=i and m.ended_on is null and m.admitted_on<=d)) then raise exception 'Active membership and valid end date required';end if;
  update inner_compass.assessment_cohort_memberships set ended_on=d,end_reason=why,ended_by=u,ended_at=now() where org_id=p_org and cohort_id=c.id and person_id=any(ids) and ended_on is null;
 else raise exception 'Unknown membership action';end if;
 get diagnostics n=row_count;
 update inner_compass.assessment_cohorts set revision=revision+1,updated_at=now(),updated_by=u where org_id=p_org and id=c.id returning * into c;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_cohort_member_'||p_action,jsonb_build_object('actor',u,'cohort_id',c.id,'person_ids',ids,'date',d,'reason',why,'count',n));
 return jsonb_build_object('org_id',p_org,'cohort',to_jsonb(c),'count',n);
end $$;
revoke all on function inner_compass.cohort_members(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.cohort_members(uuid,text,jsonb) to authenticated;
create function public.ic_cohort_members(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select inner_compass.cohort_members(p_org,p_action,p_payload)$$;
revoke all on function public.ic_cohort_members(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_cohort_members(uuid,text,jsonb) to authenticated;
