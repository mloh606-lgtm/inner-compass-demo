create or replace function public.ic_coaching_interventions(p_org uuid,p_person uuid,p_action text,p_title text default null,p_assessment uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null or not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then raise exception 'Coaching access denied' using errcode='42501'; end if;
 if p_action='read' then
 return coalesce((select jsonb_agg(jsonb_build_object('id',id,'person_id',person_id,'title',title,'created_at',created_at,'updated_at',updated_at,'assessment_assignment_id',assessment_assignment_id,'objectives',objectives,'status',status,'outcome',outcome,'revision',revision) order by created_at desc,id) from inner_compass.coaching_interventions where org_id=p_org and person_id=p_person and author_id=auth.uid()),'[]'::jsonb);
 elsif p_action='create' then
 if p_assessment is not null and not exists(select 1 from inner_compass.assignments where org_id=p_org and person_id=p_person and id=p_assessment and status='completed') then raise exception 'Assessment reference unavailable' using errcode='42501'; end if;
 insert into inner_compass.coaching_interventions(org_id,person_id,author_id,title,assessment_assignment_id) values(p_org,p_person,auth.uid(),btrim(p_title),p_assessment) returning id into v_id;
 return jsonb_build_object('ok',true,'id',v_id,'person_id',p_person);
 end if;
 raise exception 'Unsupported action' using errcode='22023';
end $$;
