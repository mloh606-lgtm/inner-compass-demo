alter table inner_compass.coaching_interventions add column objectives text not null default '' check(length(objectives)<=10000), add column status text not null default 'planned' check(status in ('planned','in_progress','on_hold','completed','cancelled')), add column outcome text not null default '' check(length(outcome)<=10000), add column updated_at timestamptz not null default now(), add column revision integer not null default 0;
create function public.ic_coaching_intervention_update(p_org uuid,p_person uuid,p_id uuid,p_revision integer,p_objectives text,p_status text,p_outcome text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_revision integer;
begin
 if auth.uid() is null or not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then raise exception 'Coaching access denied' using errcode='42501'; end if;
 if p_status='completed' and coalesce(length(btrim(p_outcome)),0)=0 then raise exception 'Outcome required for completion' using errcode='22023'; end if;
 update inner_compass.coaching_interventions set objectives=p_objectives,status=p_status,outcome=p_outcome,updated_at=now(),revision=revision+1 where org_id=p_org and person_id=p_person and id=p_id and author_id=auth.uid() and revision=p_revision returning revision into v_revision;
 if not found then raise exception 'Intervention unavailable or revision conflict' using errcode='40001'; end if;
 return jsonb_build_object('ok',true,'revision',v_revision);
end $$;
revoke all on function public.ic_coaching_intervention_update(uuid,uuid,uuid,integer,text,text,text) from public,anon,authenticated;
grant execute on function public.ic_coaching_intervention_update(uuid,uuid,uuid,integer,text,text,text) to authenticated;
create or replace function public.ic_coaching_interventions(p_org uuid,p_person uuid,p_action text,p_title text default null,p_assessment uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null or not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then raise exception 'Coaching access denied' using errcode='42501'; end if;
 if p_action='read' then
 return coalesce((select jsonb_agg(jsonb_build_object('id',id,'person_id',person_id,'title',title,'created_at',created_at,'assessment_assignment_id',assessment_assignment_id,'objectives',objectives,'status',status,'outcome',outcome,'revision',revision) order by created_at desc,id) from inner_compass.coaching_interventions where org_id=p_org and person_id=p_person and author_id=auth.uid()),'[]'::jsonb);
 elsif p_action='create' then
 if p_assessment is not null and not exists(select 1 from inner_compass.assignments where org_id=p_org and person_id=p_person and id=p_assessment and status='completed') then raise exception 'Assessment reference unavailable' using errcode='42501'; end if;
 insert into inner_compass.coaching_interventions(org_id,person_id,author_id,title,assessment_assignment_id) values(p_org,p_person,auth.uid(),btrim(p_title),p_assessment) returning id into v_id;
 return jsonb_build_object('ok',true,'id',v_id,'person_id',p_person);
 end if;
 raise exception 'Unsupported action' using errcode='22023';
end $$;
