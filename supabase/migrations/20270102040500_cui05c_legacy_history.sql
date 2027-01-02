-- Read-only legacy history; preserve original assessment linkage and author confidentiality.
create function public.ic_coaching_legacy_history(p_org uuid,p_person uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then raise exception 'Coaching access denied' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',s.session_id,'assignment_id',s.assignment_id,'record',s.session_record,'saved_at',s.saved_at) order by s.saved_at desc,s.session_id) from inner_compass.coaching_session_records s join inner_compass.assignments a on a.org_id=s.org_id and a.id=s.assignment_id where s.org_id=p_org and a.person_id=p_person and s.author_id=auth.uid()),'[]'::jsonb);
end $$;
revoke all on function public.ic_coaching_legacy_history(uuid,uuid) from public,anon,authenticated;
grant execute on function public.ic_coaching_legacy_history(uuid,uuid) to authenticated;
