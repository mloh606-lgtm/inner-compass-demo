-- CUI-06A: minimal coach-scoped development register; no private text.
create function public.ic_coaching_development_register(p_org uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'person_id',i.person_id,'status',i.status,'created_at',i.created_at,'updated_at',i.updated_at,'type','coaching') order by i.updated_at desc,i.id),'[]'::jsonb)
 from inner_compass.coaching_interventions i
 where i.org_id=p_org and i.author_id=auth.uid() and auth.uid() is not null
 and inner_compass.can_access_candidate(i.org_id,i.person_id,'coach')
$$;
revoke all on function public.ic_coaching_development_register(uuid) from public,anon,authenticated;
grant execute on function public.ic_coaching_development_register(uuid) to authenticated;
