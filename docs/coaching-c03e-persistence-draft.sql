-- Draft, not applied. Existing sandbox storage remains unchanged.
begin;
create table inner_compass.coaching_session_records (
 org_id uuid not null,
 assignment_id uuid not null,
 session_id text not null check (length(session_id) between 1 and 200),
 author_id uuid not null,
 session_record jsonb not null check (jsonb_typeof(session_record)='object' and octet_length(session_record::text)<=20000),
 saved_at timestamptz not null default now(),
 primary key(org_id,assignment_id,session_id)
);
alter table inner_compass.coaching_session_records enable row level security;
revoke all on inner_compass.coaching_session_records from public, anon, authenticated;
create function inner_compass.coaching_session_access(p_org uuid,p_assignment uuid,p_action text,p_record jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_person uuid; v_session text;
begin
 select person_id into v_person from inner_compass.assignments where org_id=p_org and id=p_assignment;
 if auth.uid() is null or v_person is null or not inner_compass.can_access_candidate(p_org,v_person,'coach') then
 raise exception 'Coaching access denied' using errcode='42501'; end if;
 if p_action='read' then
 return coalesce((select jsonb_agg(session_record order by saved_at,session_id) from inner_compass.coaching_session_records where org_id=p_org and assignment_id=p_assignment and author_id=auth.uid()),'[]'::jsonb);
 elsif p_action='save' then
 v_session:=p_record->>'id';
 insert into inner_compass.coaching_session_records(org_id,assignment_id,session_id,author_id,session_record) values(p_org,p_assignment,v_session,auth.uid(),p_record) on conflict do nothing;
 if not exists(select 1 from inner_compass.coaching_session_records where org_id=p_org and assignment_id=p_assignment and session_id=v_session and author_id=auth.uid() and session_record=p_record) then raise exception 'Session conflict'; end if;
 return jsonb_build_object('ok',true);
 end if;
 raise exception 'Unsupported action';
end $$;
revoke all on function inner_compass.coaching_session_access(uuid,uuid,text,jsonb) from public,anon,authenticated;
-- Narrow authenticated adapter; inner function independently verifies MFA and client scope.
create function public.ic_coaching_sessions(p_org uuid,p_assignment uuid,p_action text,p_record jsonb default null)
returns jsonb language sql security definer set search_path='' as $
 select inner_compass.coaching_session_access(p_org,p_assignment,p_action,p_record)
$;
revoke all on function public.ic_coaching_sessions(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_coaching_sessions(uuid,uuid,text,jsonb) to authenticated;
-- Client integration and authenticated regression tests pending.
commit;
