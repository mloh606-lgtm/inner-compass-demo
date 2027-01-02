-- Draft: apply only after review and authenticated tests.
begin;
create function public.ic_my_coaching_appointments(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='employee') then
 raise exception 'Employee access required' using errcode='42501';
 end if;
 return coalesce((select jsonb_agg(jsonb_build_object(
 'id',e.id,'start_at',e.start_at,'end_at',e.end_at,'status',e.status,
 'title','Coaching appointment','location',e.location_label,'coach',e.owner_label
 ) order by e.start_at,e.id)
 from inner_compass.calendar_events e
 where e.org_id=p_org and e.origin_kind='coaching'
 and inner_compass.can_access_candidate(p_org,e.person_id,'employee')
 ),'[]'::jsonb);
end $$;
revoke all on function public.ic_my_coaching_appointments(uuid) from public,anon,authenticated;
grant execute on function public.ic_my_coaching_appointments(uuid) to authenticated;
commit;
