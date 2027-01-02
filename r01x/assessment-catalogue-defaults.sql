-- Catalogue only: documented source releases, not adapter conformance or competency certification.
begin;
create table inner_compass.assessment_product_catalogue(
 product_id text primary key references inner_compass.products(id),
 assessment_version text not null,
 purpose text not null,
 category text not null,
 audience text not null,
 prerequisites text not null,
 certification text not null,
 outcome_type text not null check(outcome_type in ('diagnostic','certifying','qualifying')),
 source_note text not null
);
alter table inner_compass.assessment_product_catalogue enable row level security;
revoke all on inner_compass.assessment_product_catalogue from public,anon,authenticated;
insert into inner_compass.assessment_product_catalogue values
 ('apx','V13.11','Leadership readiness & role fit','Leadership assessment','Managers / leadership candidates','No formal prerequisite recorded.','Leadership readiness, leadership index and role-fit evidence. No automatic promotion or certification.','diagnostic','APX V13.11 cohort workbook. Catalogue release; adapter version is not certified.'),
 ('born','V1.16','Work preferences & role matching','Work orientation','Job candidates / employees','No formal prerequisite recorded.','Work preferences and contribution style; interview and role-exploration aid, not technical competence certification.','diagnostic','BORN V1.16 full-report workbook and BORN pre-employment screening product description. API release not confirmed.'),
 ('leadersignature','V9.18','Leadership style & development','Leadership profile','Managers / leaders','No formal prerequisite recorded.','Leadership profile for development conversations; no standalone proficiency certification recorded.','diagnostic','LeaderSignature V9.18 workbook filename; scoring reference and integration version not independently confirmed.'),
 ('pipo360','V6','Multi-rater leadership feedback','360° feedback','Managers / leaders','Identify the subject and participating raters.','Colleague feedback and development insights; not standalone proficiency certification.','diagnostic','PIPO360 V6 development-plan workbook. Catalogue release; adapter version is not certified.'),
 ('vorse','VORSE-CORE-5.0.1','Working style & preferences','Behavioural profile','Employees / individuals','No formal prerequisite recorded.','VORSE preference dimensions; not a proficiency or promotion certification.','diagnostic','Native engine version recorded in existing VORSE results.');
CREATE OR REPLACE FUNCTION inner_compass.assessment_inventory(p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare sandbox constant uuid:='10000000-0000-4000-8000-000000000001'; defs jsonb;
begin
 if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or coalesce(auth.jwt()->>'is_anonymous','false')<>'false'
    or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now()))
    or p_org is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin')
 then raise exception 'Authorised HR administrator with verified MFA required' using errcode='42501';end if;
 if p_org=sandbox then
  if not exists(select 1 from inner_compass.organisations o where o.id=p_org and o.name='Transport Group')
    or not exists(select 1 from inner_compass.people p where p.org_id=p_org)
    or exists(select 1 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic' is distinct from 'true')
  then raise exception 'Isolated Transport inventory required' using errcode='42501';end if;
  defs:=jsonb_build_object('definitions','[]'::jsonb,'history','[]'::jsonb,'competencies','[]'::jsonb);
 else defs:=inner_compass.assessment_definitions(p_org,'read','{}'::jsonb);
 end if;
 -- Shared instrument descriptors are fallback metadata, never organisation-specific result mappings.
 defs:=jsonb_set(defs,'{definitions}',coalesce(defs->'definitions','[]'::jsonb)||coalesce((
  select jsonb_agg(to_jsonb(d)||jsonb_build_object('revision',0) order by d.product_id)
  from inner_compass.assessment_product_catalogue d
  where exists(select 1 from inner_compass.assessment_exchange_profiles f where f.product_id=d.product_id and (f.owner_org_id is null or f.owner_org_id=p_org))
  and not exists(select 1 from jsonb_array_elements(coalesce(defs->'definitions','[]'::jsonb)) j where j->>'product_id'=d.product_id)
 ),'[]'::jsonb));
 return jsonb_build_object(
 'organisation',(select jsonb_build_object('id',o.id,'name',o.name) from inner_compass.organisations o where o.id=p_org),
 'read_only',p_org=sandbox,
 'definitions',defs,
 'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'channel',p.channel,'adapter_kind',f.adapter_kind,'contract',f.contract_version,'readiness',f.readiness,'organisation_owned',f.owner_org_id is not null,'conformance_version',f.conformance_version,'conformance_at',f.conformance_at,'validated_versions',coalesce((select jsonb_agg(v.assessment_version order by v.assessment_version) from inner_compass.assessment_adapter_versions v where v.product_id=p.id),'[]'::jsonb),
 'campaign_count',coalesce(u.campaign_count,0),'candidate_count',coalesce(u.candidate_count,0),'completed_count',coalesce(u.completed_count,0)) order by p.name)
 from inner_compass.products p join inner_compass.assessment_exchange_profiles f on f.product_id=p.id
 left join (select a.product_id,count(distinct a.campaign_id) campaign_count,count(distinct a.person_id) candidate_count,count(distinct a.person_id) filter(where a.status='completed') completed_count
 from inner_compass.assignments a join inner_compass.people x on (x.org_id,x.id)=(a.org_id,a.person_id)
 where a.org_id=p_org and a.status<>'cancelled' and (p_org=sandbox or coalesce(x.career->>'synthetic','false')<>'true') group by a.product_id) u on u.product_id=p.id
 where f.owner_org_id is null or f.owner_org_id=p_org),'[]'::jsonb),
 'mappings',coalesce((select jsonb_agg(jsonb_build_object('product_id',product_id,'assessment_version',assessment_version,'mapping_version',mapping_version,'dimension_map',dimension_map,'created_at',created_at) order by product_id,assessment_version,mapping_version) from inner_compass.assessment_dimension_mappings where org_id=p_org),'[]'::jsonb)
 );
end; $function$;
notify pgrst,'reload schema';
commit;
