create function public.ic_coaching_client_snapshot(p_org uuid,p_person uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('interventions',public.ic_coaching_interventions(p_org,p_person,'read',null,null),'legacy',public.ic_coaching_legacy_history(p_org,p_person))
$$;
revoke all on function public.ic_coaching_client_snapshot(uuid,uuid) from public,anon,authenticated;
grant execute on function public.ic_coaching_client_snapshot(uuid,uuid) to authenticated;
