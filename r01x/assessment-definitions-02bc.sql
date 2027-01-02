-- 02B/02C: organisation-scoped, append-only assessment definitions.
-- Deploy with the matching assessment-replan UI. No result or scoring mutations.
begin;
create table inner_compass.assessment_definition_revisions (
 org_id uuid not null,
 product_id text not null references inner_compass.products(id),
 revision integer not null check (revision > 0),
 assessment_version text not null check(length(btrim(assessment_version)) between 1 and 200),
 purpose text not null check(length(btrim(purpose)) between 1 and 500),
 category text not null check(length(btrim(category)) between 1 and 100),
 audience text not null check(length(btrim(audience)) between 1 and 200),
 prerequisites text not null default '' check(length(prerequisites)<=2000),
 certification text not null default '' check(length(certification)<=2000),
 outcome_type text not null default '' check(outcome_type in ('','diagnostic','certifying','qualifying')),
 created_by uuid not null,
 created_at timestamptz not null default now(),
 primary key(org_id,product_id,revision)
);
alter table inner_compass.assessment_definition_revisions enable row level security;
revoke all on inner_compass.assessment_definition_revisions from public,anon,authenticated;

create function inner_compass.assessment_definitions(p_org uuid,p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_product text;
 v_revision integer;
 v_expected integer;
 v_saved inner_compass.assessment_definition_revisions%rowtype;
begin
 -- Same live-session, MFA and organisation scope as existing r01_bank.
 if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or coalesce(auth.jwt()->>'is_anonymous','false')<>'false'
    or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id'
      and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now()))
    or p_org is null or p_org='10000000-0000-4000-8000-000000000001'::uuid
    or not exists(select 1 from inner_compass.authorised_memberships() m
      where m.org_id=p_org and m.access_role='hr_admin') then
   raise exception 'Authorised HR administrator with verified MFA required' using errcode='42501';
 end if;
 if p_action='read' then
   return jsonb_build_object(
     'definitions',coalesce((select jsonb_agg(to_jsonb(d) - 'created_by' - 'org_id' order by d.product_id)
       from (select distinct on (r.product_id) r.* from inner_compass.assessment_definition_revisions r
         where r.org_id=p_org and exists(select 1 from inner_compass.assessment_exchange_profiles p
           where p.product_id=r.product_id and (p.owner_org_id is null or p.owner_org_id=p_org))
         order by r.product_id,r.revision desc) d),'[]'::jsonb),
     'history',coalesce((select jsonb_agg(jsonb_build_object('product_id',r.product_id,'revision',r.revision,
       'assessment_version',r.assessment_version,'created_at',r.created_at) order by r.revision desc)
       from inner_compass.assessment_definition_revisions r where r.org_id=p_org
       and exists(select 1 from inner_compass.assessment_exchange_profiles p
         where p.product_id=r.product_id and (p.owner_org_id is null or p.owner_org_id=p_org))),'[]'::jsonb),
     'competencies',coalesce((select jsonb_agg(distinct jsonb_build_object('product_id',m.product_id,
       'assessment_version',m.assessment_version,'code',c.code,'name',c.name,
       'conflict',exists(select 1 from inner_compass.competency_assessment_mappings o
         where o.org_id=p_org and o.competency_id=m.competency_id and o.product_id<>m.product_id
           and o.validation_state='validated')))
       from inner_compass.competency_assessment_mappings m
       join inner_compass.competency_library c on c.org_id=m.org_id and c.id=m.competency_id
       where m.org_id=p_org and m.validation_state='validated' and c.active
       and exists(select 1 from inner_compass.assessment_exchange_profiles p
         where p.product_id=m.product_id and (p.owner_org_id is null or p.owner_org_id=p_org))),'[]'::jsonb));
 elsif p_action='save' then
   if jsonb_typeof(p_payload) is distinct from 'object' or exists(
     select 1 from jsonb_object_keys(p_payload) k where k not in
     ('product_id','expected_revision','assessment_version','purpose','category','audience','prerequisites','certification','outcome_type'))
     or jsonb_typeof(p_payload->'expected_revision') is distinct from 'number'
     or (p_payload->>'expected_revision') !~ '^[0-9]{1,9}$'
     or exists(select 1 from jsonb_each(p_payload) e where e.key<>'expected_revision' and jsonb_typeof(e.value)<>'string') then
      raise exception 'Invalid definition payload' using errcode='22023';
   end if;
   v_product:=p_payload->>'product_id';
   v_expected:=(p_payload->>'expected_revision')::integer;
   if not exists(select 1 from inner_compass.assessment_exchange_profiles p
     where p.product_id=v_product and (p.owner_org_id is null or p.owner_org_id=p_org)) then
     raise exception 'Assessment unavailable in organisation' using errcode='42501';
   end if;
   perform pg_advisory_xact_lock(hashtextextended(p_org::text||':'||v_product,0));
   select coalesce(max(r.revision),0) into v_revision from inner_compass.assessment_definition_revisions r
     where r.org_id=p_org and r.product_id=v_product;
   if v_revision<>v_expected then raise exception 'Definition changed. Close and reload before editing.' using errcode='40001'; end if;
   insert into inner_compass.assessment_definition_revisions(org_id,product_id,revision,assessment_version,purpose,category,audience,prerequisites,certification,outcome_type,created_by)
   values(p_org,v_product,v_revision+1,btrim(p_payload->>'assessment_version'),btrim(p_payload->>'purpose'),
      btrim(p_payload->>'category'),btrim(p_payload->>'audience'),btrim(coalesce(p_payload->>'prerequisites','')),
      btrim(coalesce(p_payload->>'certification','')),coalesce(p_payload->>'outcome_type',''),auth.uid())
   returning * into v_saved;
   return to_jsonb(v_saved)-'created_by'-'org_id';
 else raise exception 'Unknown definition action' using errcode='22023';
 end if;
end; $$;
revoke all on function inner_compass.assessment_definitions(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.assessment_definitions(uuid,text,jsonb) to authenticated;
create function public.ic_assessment_definitions(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
 select inner_compass.assessment_definitions(p_org,p_action,p_payload);
$$;
revoke all on function public.ic_assessment_definitions(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_assessment_definitions(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
