-- 11F: explicitly labelled synthetic examination fixtures in the existing demo organisation only.
do $$
declare o uuid:='10000000-0000-4000-8000-000000000001'; actor uuid:=gen_random_uuid(); c uuid; g uuid; camp uuid; d uuid; p uuid; ass uuid; i int; j int; nm text; snapshot jsonb; people_ids jsonb; answers jsonb; yr int:=extract(year from current_date); ref text; start_at timestamptz; end_at timestamptz;
begin
 if not exists(select 1 from inner_compass.organisations where id=o and name='Transport Group') then raise exception 'Designated demonstration organisation missing';end if;
 if exists(select 1 from inner_compass.assessment_cohorts where org_id=o and name like 'Demo · NADI %') then raise exception '11F fixtures already exist';end if;
 for i in 1..3 loop
  nm:=case i when 1 then 'Demo · NADI Leadership Intake A' when 2 then 'Demo · NADI Supervisor Intake B' else 'Demo · NADI Graduate Intake C' end;
  insert into inner_compass.assessment_cohorts(org_id,name,cohort_year,intake,batch,state,created_by,updated_by) values(o,nm,yr,'January','B0'||i,case when i=3 then 'draft' else 'registered' end,actor,actor) returning id into c;
  if i<3 then
   insert into inner_compass.talent_groups(org_id,name,category,description,created_by,updated_by) values(o,'Demo source group · NADI B0'||i,'Demo assessment source','Synthetic examination fixture; separate from formal registration',actor,actor) returning id into g;
   insert into inner_compass.campaigns(org_id,name) values(o,'Demo · NADI Examination B0'||i) returning id into camp;
   start_at:=case when i=1 then now()-interval '7 days' else now()+interval '2 days' end;
   end_at:=case when i=1 then now()-interval '1 day' else now()+interval '9 days' end;
   insert into inner_compass.campaign_reviews(org_id,campaign_id,kind,stage,start_date,due_date,criteria,created_by,particulars) values(o,camp,'assessment','open',start_at::date,end_at::date,'Demonstration only; synthetic assessment data',actor,jsonb_build_object('owner','Demo examination office'));
   if inner_compass.delivery_configured_version(o,'vorse') is distinct from '5.2.0' then raise exception 'Native NADI version unavailable';end if;
   insert into inner_compass.assessment_deliveries(org_id,campaign_id,group_id,product_id,assessment_version,opens_at,closes_at,state,created_by,access_mode) values(o,camp,g,'vorse','5.2.0',start_at,end_at,case when i=1 then 'closed' else 'draft' end,actor,'staff_id_required') returning id into d;
  end if;
  people_ids:='[]';
  for j in 1..case when i=3 then 3 else 6 end loop
   ref:='DEMO-NADI-11-'||i||'-'||lpad(j::text,2,'0');
   insert into inner_compass.people(org_id,employee_ref,display_name,career,revision) values(o,ref,'Demo Candidate '||chr(64+i)||lpad(j::text,2,'0'),jsonb_build_object('department','Demo Academy','position','Assessment participant'),1) returning id into p;
   insert into inner_compass.assessment_cohort_memberships(org_id,cohort_id,person_id,admitted_on,admission_reason,admitted_by) values(o,c,p,(now()-interval '10 days')::date,'Synthetic examination registration',actor);
   people_ids:=people_ids||jsonb_build_array(p);
   if i<3 then
    insert into inner_compass.talent_group_memberships(org_id,group_id,person_id,from_date,admission_reason,admitted_by,updated_by) values(o,g,p,(now()-interval '10 days')::date,'Demo legacy delivery source',actor,actor);
    insert into inner_compass.assignments(org_id,person_id,product_id,campaign_id,due_date,status) values(o,p,'vorse',camp,end_at::date,case when i=1 and j<=4 then 'in_progress' else 'assigned' end) returning id into ass;
    insert into inner_compass.assessment_delivery_assignments(org_id,delivery_id,assignment_id) values(o,d,ass);
    if i=1 and j<=4 then
     select jsonb_agg(case when (k*j+j)%5<2 then 'L' else 'R' end order by k) into answers from generate_series(1,30) k;
     insert into inner_compass.assessment_candidate_attempts(org_id,delivery_id,candidate_name,assignment_id,created_at,submitted_at,answers,native_result) values(o,d,'Demo Candidate A'||lpad(j::text,2,'0'),ass,start_at+interval '1 hour',start_at+interval '2 hours',answers,inner_compass.norse_native_score(answers));
    end if;
   end if;
  end loop;
  if i<3 then
   update inner_compass.campaign_reviews set cohort_snapshot=jsonb_build_array(jsonb_build_object('id',g,'name','Demo source group · NADI B0'||i,'members',people_ids)) where org_id=o and campaign_id=camp;
   insert into inner_compass.assessment_cohort_sessions(org_id,cohort_id,delivery_id,name,created_by) values(o,c,d,'NADI Examination · Batch B0'||i,actor);
  end if;
  insert into inner_compass.audit_events(org_id,event_type,details) values(o,'assessment_cohort_demo_fixture',jsonb_build_object('source','Increment 11F migration','system_seed_id',actor,'cohort_id',c,'synthetic_only',true));
 end loop;
end $$;
