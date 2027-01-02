-- Increment 06: definition-and-count inventory only; no person-level payload.
begin;
create function inner_compass.assessment_inventory(p_org uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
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
end; $$;
revoke all on function inner_compass.assessment_inventory(uuid) from public,anon,authenticated;
grant execute on function inner_compass.assessment_inventory(uuid) to authenticated;
create function public.ic_assessment_inventory(p_org uuid) returns jsonb language sql security invoker set search_path='' as $$select inner_compass.assessment_inventory(p_org);$$;
revoke all on function public.ic_assessment_inventory(uuid) from public,anon,authenticated;
grant execute on function public.ic_assessment_inventory(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
