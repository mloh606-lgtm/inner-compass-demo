-- 11D: schedule a formal cohort against an existing native delivery.
-- The native delivery remains the authoritative session window and attempt/result source.
create table inner_compass.assessment_cohort_sessions (
 org_id uuid not null,id uuid not null default gen_random_uuid(),cohort_id uuid not null,delivery_id uuid not null,
 name text not null check(length(btrim(name)) between 1 and 160),created_at timestamptz not null default now(),created_by uuid not null,
 primary key(org_id,id),unique(org_id,delivery_id),
 foreign key(org_id,cohort_id) references inner_compass.assessment_cohorts(org_id,id),
 foreign key(org_id,delivery_id) references inner_compass.assessment_deliveries(org_id,id)
);
alter table inner_compass.assessment_cohort_sessions enable row level security;
revoke all on inner_compass.assessment_cohort_sessions from public,anon,authenticated;
create policy assessment_cohort_sessions_rpc_only on inner_compass.assessment_cohort_sessions for all to anon,authenticated using(false) with check(false);
create function inner_compass.cohort_sessions(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c inner_compass.assessment_cohorts%rowtype; d inner_compass.assessment_deliveries%rowtype; s inner_compass.assessment_cohort_sessions%rowtype; a timestamptz; b timestamptz;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() x where x.org_id=p_org and x.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501';end if;
 perform inner_compass.r03_management(p_org,'read','{}');
 if p_action='read' then return jsonb_build_object('org_id',p_org,'sessions',(select coalesce(jsonb_agg(to_jsonb(s0)||jsonb_build_object('cohort_reference',c0.reference,'cohort_name',c0.name,'product_id',d0.product_id,'assessment_version',d0.assessment_version,'opens_at',d0.opens_at,'closes_at',d0.closes_at,'state',d0.state,'submitted',(select count(*) from inner_compass.assessment_candidate_attempts t where t.org_id=p_org and t.delivery_id=d0.id and t.submitted_at is not null)) order by d0.opens_at),'[]') from inner_compass.assessment_cohort_sessions s0 join inner_compass.assessment_cohorts c0 on c0.org_id=s0.org_id and c0.id=s0.cohort_id join inner_compass.assessment_deliveries d0 on d0.org_id=s0.org_id and d0.id=s0.delivery_id where s0.org_id=p_org));end if;
 if p_action<>'schedule' then raise exception 'Unknown session action';end if;
 select * into c from inner_compass.assessment_cohorts where org_id=p_org and id=(p_payload->>'cohort_id')::uuid for update;
 if not found or c.state<>'registered' or c.revision is distinct from (p_payload->>'cohort_revision')::bigint then raise exception 'Registered, unchanged cohort required';end if;
 select * into d from inner_compass.assessment_deliveries where org_id=p_org and id=(p_payload->>'delivery_id')::uuid for update;
 if not found or d.state<>'draft' or d.revision is distinct from (p_payload->>'delivery_revision')::bigint then raise exception 'Unchanged draft delivery required';end if;
 if not exists(select 1 from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.ended_on is null) then raise exception 'Admit participants first';end if;
 if exists((select m.person_id from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.ended_on is null) except (select a0.person_id from inner_compass.assessment_delivery_assignments da join inner_compass.assignments a0 on a0.org_id=da.org_id and a0.id=da.assignment_id where da.org_id=p_org and da.delivery_id=d.id and a0.status<>'cancelled')) or exists((select a0.person_id from inner_compass.assessment_delivery_assignments da join inner_compass.assignments a0 on a0.org_id=da.org_id and a0.id=da.assignment_id where da.org_id=p_org and da.delivery_id=d.id and a0.status<>'cancelled') except (select m.person_id from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.ended_on is null)) then raise exception 'Delivery assignments must match the admitted cohort exactly';end if;
 a:=(p_payload->>'opens_at')::timestamptz;b:=(p_payload->>'closes_at')::timestamptz;
 if a is null or b is null or b<=a or b<=now() or a<d.opens_at or b>d.closes_at then raise exception 'Choose a valid future closing time within the campaign delivery window';end if;
 if d.access_mode<>'staff_id_required' then raise exception 'Use staff ID required delivery for registered cohorts';end if;
 insert into inner_compass.assessment_cohort_sessions(org_id,cohort_id,delivery_id,name,created_by) values(p_org,c.id,d.id,btrim(p_payload->>'name'),u) returning * into s;
 update inner_compass.assessment_deliveries set opens_at=a,closes_at=b,revision=revision+1 where org_id=p_org and id=d.id;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_cohort_session_scheduled',jsonb_build_object('actor',u,'cohort_id',c.id,'delivery_id',d.id,'session_id',s.id,'opens_at',a,'closes_at',b));
 return jsonb_build_object('org_id',p_org,'session',to_jsonb(s));
end $$;
revoke all on function inner_compass.cohort_sessions(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.cohort_sessions(uuid,text,jsonb) to authenticated;
create function public.ic_cohort_sessions(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select inner_compass.cohort_sessions(p_org,p_action,p_payload)$$;
revoke all on function public.ic_cohort_sessions(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_cohort_sessions(uuid,text,jsonb) to authenticated;
