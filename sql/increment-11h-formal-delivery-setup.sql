-- 11H: create the entire native assessment delivery from a registered cohort in one transaction.
create function inner_compass.cohort_setup(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c inner_compass.assessment_cohorts%rowtype; g uuid; campaign uuid:=gen_random_uuid(); d jsonb; session_result jsonb; a timestamptz; b timestamptz; nm text; sn text; n integer; start_day date; due_day date;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() x where x.org_id=p_org and x.access_role='hr_admin') then raise exception 'HR administrator access required' using errcode='42501';end if;
 perform inner_compass.r03_management(p_org,'read','{}');
 if p_action='read' then return jsonb_build_object('org_id',p_org,'cohorts',(select coalesce(jsonb_agg(to_jsonb(c0)||jsonb_build_object('admitted',(select count(*) from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c0.id and m.ended_on is null),'scheduled',exists(select 1 from inner_compass.assessment_cohort_sessions s where s.org_id=p_org and s.cohort_id=c0.id)) order by c0.created_at desc),'[]') from inner_compass.assessment_cohorts c0 where c0.org_id=p_org)); end if;
 if p_action<>'create' or jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>16000 then raise exception 'Invalid setup request';end if;
 select * into c from inner_compass.assessment_cohorts where org_id=p_org and id=(p_payload->>'cohort_id')::uuid for update;
 if not found or c.state<>'registered' or c.revision is distinct from (p_payload->>'revision')::bigint then raise exception 'Select an unchanged registered cohort';end if;
 if exists(select 1 from inner_compass.assessment_cohort_sessions s where s.org_id=p_org and s.cohort_id=c.id) then raise exception 'Cohort already has a scheduled delivery; manage it on the Delivery Board';end if;
 if p_payload->>'product_id' is distinct from 'vorse' or inner_compass.delivery_configured_version(p_org,'vorse') is distinct from '5.2.0' then raise exception 'Verified NADI 5.2.0 required';end if;
 nm:=trim(p_payload->>'campaign_name');sn:=trim(p_payload->>'session_name');a:=(p_payload->>'opens_at')::timestamptz;b:=(p_payload->>'closes_at')::timestamptz;
 if coalesce(length(nm),0) not between 1 and 160 or coalesce(length(sn),0) not between 1 and 160 or a is null or b is null or a>=b or b<=now() then raise exception 'Campaign name, session name and valid schedule required';end if;
 start_day:=(a at time zone 'Asia/Kuala_Lumpur')::date;due_day:=(b at time zone 'Asia/Kuala_Lumpur')::date;
 select count(*) into n from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.ended_on is null;
 if n not between 1 and 1000 then raise exception 'Admit 1–1000 participants before setup';end if;
 insert into inner_compass.talent_groups(org_id,name,category,description,created_by,updated_by) values(p_org,'Assessment source · '||c.reference,'Assessment delivery source','Technical snapshot for native delivery; formal cohort '||c.reference,u,u) returning id into g;
 insert into inner_compass.talent_group_memberships(org_id,group_id,person_id,from_date,admission_reason,admitted_by,updated_by) select p_org,g,m.person_id,m.admitted_on,'Registered assessment cohort '||c.reference,u,u from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.ended_on is null;
 perform inner_compass.r09_campaigns(p_org,'create',jsonb_build_object('campaign_id',campaign,'kind','assessment','name',nm,'start_date',start_day,'due_date',due_day,'group_ids',jsonb_build_array(g),'particulars',jsonb_build_object('objective','Registered assessment cohort '||c.reference)));
 insert into inner_compass.assignments(org_id,person_id,product_id,campaign_id,due_date,status) select p_org,m.person_id,'vorse',campaign,due_day,'assigned' from inner_compass.assessment_cohort_memberships m where m.org_id=p_org and m.cohort_id=c.id and m.ended_on is null;
 d:=inner_compass.delivery_setup(p_org,'create',jsonb_build_object('campaign_id',campaign,'group_id',g,'product_id','vorse','access_mode','staff_id_required'));
 session_result:=inner_compass.cohort_sessions(p_org,'schedule',jsonb_build_object('cohort_id',c.id,'cohort_revision',c.revision,'delivery_id',d->>'id','delivery_revision',d->>'revision','name',sn,'opens_at',a,'closes_at',b));
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'formal_assessment_setup',jsonb_build_object('actor',u,'cohort_id',c.id,'campaign_id',campaign,'delivery_id',d->>'id','assigned',n));
 return jsonb_build_object('org_id',p_org,'delivery_id',d->>'id','campaign_id',campaign,'assigned',n,'session',session_result->'session');
end $$;
revoke all on function inner_compass.cohort_setup(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.cohort_setup(uuid,text,jsonb) to authenticated;
create function public.ic_cohort_setup(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select inner_compass.cohort_setup(p_org,p_action,p_payload)$$;
revoke all on function public.ic_cohort_setup(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_cohort_setup(uuid,text,jsonb) to authenticated;
