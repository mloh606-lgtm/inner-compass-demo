-- Increment 11B: formal assessment cohort master (independent of talent groups).
create sequence inner_compass.assessment_cohort_ref_seq;
create table inner_compass.assessment_cohorts (
 org_id uuid not null references inner_compass.organisations(id),
 id uuid not null default gen_random_uuid(),
 reference text not null default ('AC-' || lpad(nextval('inner_compass.assessment_cohort_ref_seq')::text,8,'0')),
 name text not null check (length(btrim(name)) between 1 and 160),
 cohort_year integer not null check (cohort_year between 2000 and 2100),
 intake text not null check (length(btrim(intake)) between 1 and 80),
 batch text not null check (length(btrim(batch)) between 1 and 80),
 state text not null default 'draft' check (state in ('draft','registered','closed')),
 revision bigint not null default 1,
 created_at timestamptz not null default now(),
 created_by uuid not null,
 updated_at timestamptz not null default now(),
 updated_by uuid not null,
 primary key(org_id,id), unique(reference), unique(org_id,name,cohort_year,intake,batch)
);
alter table inner_compass.assessment_cohorts enable row level security;
revoke all on inner_compass.assessment_cohorts from public,anon,authenticated;
revoke all on sequence inner_compass.assessment_cohort_ref_seq from public,anon,authenticated;
create policy assessment_cohorts_rpc_only on inner_compass.assessment_cohorts for all to anon,authenticated using(false) with check(false);
create function inner_compass.cohort_master(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c inner_compass.assessment_cohorts%rowtype; before_row jsonb;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() x where x.org_id=p_org and x.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501'; end if;
 perform inner_compass.r03_management(p_org,'read','{}');
 if p_action='read' then return jsonb_build_object('org_id',p_org,'cohorts',(select coalesce(jsonb_agg(to_jsonb(x) order by x.cohort_year desc,x.created_at desc),'[]') from inner_compass.assessment_cohorts x where x.org_id=p_org)); end if;
 if p_action='create' then
  insert into inner_compass.assessment_cohorts(org_id,name,cohort_year,intake,batch,created_by,updated_by)
  values(p_org,btrim(p_payload->>'name'),(p_payload->>'year')::integer,btrim(p_payload->>'intake'),btrim(p_payload->>'batch'),u,u) returning * into c;
 elsif p_action in ('edit','register','close') then
  select * into c from inner_compass.assessment_cohorts where org_id=p_org and id=(p_payload->>'cohort_id')::uuid for update;
  if not found or c.revision is distinct from (p_payload->>'revision')::bigint then raise exception 'Cohort changed or unavailable; refresh'; end if;
  before_row:=to_jsonb(c);
  if p_action='edit' and c.state='draft' then
   update inner_compass.assessment_cohorts set name=btrim(p_payload->>'name'),cohort_year=(p_payload->>'year')::integer,intake=btrim(p_payload->>'intake'),batch=btrim(p_payload->>'batch'),updated_by=u,updated_at=now(),revision=revision+1 where org_id=p_org and id=c.id returning * into c;
  elsif (p_action='register' and c.state='draft') or (p_action='close' and c.state='registered') then
   update inner_compass.assessment_cohorts set state=case when p_action='register' then 'registered' else 'closed' end,updated_by=u,updated_at=now(),revision=revision+1 where org_id=p_org and id=c.id returning * into c;
  else raise exception 'Invalid cohort lifecycle transition';end if;
 else raise exception 'Unknown cohort action';end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_cohort_'||p_action,jsonb_build_object('actor',u,'before',before_row,'after',to_jsonb(c)));
 return jsonb_build_object('org_id',p_org,'cohort',to_jsonb(c));
end $$;
revoke all on function inner_compass.cohort_master(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.cohort_master(uuid,text,jsonb) to authenticated;
create function public.ic_cohort_master(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select inner_compass.cohort_master(p_org,p_action,p_payload)$$;
revoke all on function public.ic_cohort_master(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_cohort_master(uuid,text,jsonb) to authenticated;
