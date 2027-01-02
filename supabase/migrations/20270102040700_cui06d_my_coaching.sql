-- Employee-facing minimal intervention status; never expose coach-private text.
create function public.ic_my_coaching_interventions(p_org uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'status',i.status,'created_at',i.created_at,'updated_at',i.updated_at) order by i.updated_at desc,i.id),'[]'::jsonb)
 from inner_compass.coaching_interventions i where i.org_id=p_org and inner_compass.can_access_candidate(i.org_id,i.person_id,'employee')
$$;
revoke all on function public.ic_my_coaching_interventions(uuid) from public,anon,authenticated;
grant execute on function public.ic_my_coaching_interventions(uuid) to authenticated;
