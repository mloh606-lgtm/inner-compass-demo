create function public.ic_coaching_people(p_org uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'employee_ref',p.employee_ref,'assignments',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'product',pr.name,'status',a.status,'completed_at',r.completed_at) order by a.id) from inner_compass.assignments a join inner_compass.products pr on pr.id=a.product_id left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id where a.org_id=p.org_id and a.person_id=p.id),'[]'::jsonb)) order by p.display_name,p.id),'[]'::jsonb)
 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic' is distinct from 'true' and (inner_compass.can_access_candidate(p_org,p.id,'hr_admin') or inner_compass.can_access_candidate(p_org,p.id,'coach') or inner_compass.can_access_candidate(p_org,p.id,'assessor'))
$$;
revoke all on function public.ic_coaching_people(uuid) from public,anon,authenticated;
grant execute on function public.ic_coaching_people(uuid) to authenticated;
