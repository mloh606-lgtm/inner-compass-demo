-- CUI-05A: private SOAP sessions linked to independent interventions.
create table inner_compass.coaching_intervention_sessions (
 org_id uuid not null, intervention_id uuid not null, session_id uuid not null,
 author_id uuid not null, session_record jsonb not null check(jsonb_typeof(session_record)='object' and octet_length(session_record::text)<=20000),
 saved_at timestamptz not null default now(),
 primary key(org_id,intervention_id,session_id),
 foreign key(org_id,intervention_id) references inner_compass.coaching_interventions(org_id,id)
);
alter table inner_compass.coaching_intervention_sessions enable row level security;
revoke all on inner_compass.coaching_intervention_sessions from public,anon,authenticated;
create function public.ic_intervention_sessions(p_org uuid,p_person uuid,p_intervention uuid,p_action text,p_session uuid default null,p_record jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) or not exists(select 1 from inner_compass.coaching_interventions where org_id=p_org and person_id=p_person and id=p_intervention and author_id=auth.uid()) then raise exception 'Coaching access denied' using errcode='42501'; end if;
 if p_action='read' then return coalesce((select jsonb_agg(jsonb_build_object('id',session_id,'record',session_record,'saved_at',saved_at) order by saved_at desc,session_id) from inner_compass.coaching_intervention_sessions where org_id=p_org and intervention_id=p_intervention and author_id=auth.uid()),'[]'::jsonb);
 elsif p_action='save' then
 if p_session is null or p_record is null or coalesce(p_record->>'date','') !~ '^\d{4}-\d{2}-\d{2}$' or exists(select 1 from unnest(array['subjective','objective','assessment','plan']) as k where coalesce(length(btrim(p_record->>k)),0)<5) then raise exception 'Incomplete SOAP record' using errcode='22023'; end if;
 perform (p_record->>'date')::date;
 insert into inner_compass.coaching_intervention_sessions(org_id,intervention_id,session_id,author_id,session_record) values(p_org,p_intervention,p_session,auth.uid(),p_record) on conflict do nothing;
 if not exists(select 1 from inner_compass.coaching_intervention_sessions where org_id=p_org and intervention_id=p_intervention and session_id=p_session and author_id=auth.uid() and session_record=p_record) then raise exception 'Session conflict'; end if;
 return jsonb_build_object('ok',true,'id',p_session);
 end if;
 raise exception 'Unsupported action' using errcode='22023';
end $$;
revoke all on function public.ic_intervention_sessions(uuid,uuid,uuid,text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.ic_intervention_sessions(uuid,uuid,uuid,text,uuid,jsonb) to authenticated;
