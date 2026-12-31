-- Run only in one explicit BEGIN/ROLLBACK transaction, with temporary QA organisations and identities.
do $$
declare o uuid:=gen_random_uuid(); foreign_o uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); coach uuid:=gen_random_uuid(); hs uuid:=gen_random_uuid(); cs uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); q uuid:=gen_random_uuid(); z uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); ev uuid:=gen_random_uuid(); other_ev uuid:=gen_random_uuid(); pending_ev uuid:=gen_random_uuid(); d jsonb; n int; k text; src text; prod text;
begin
 if has_function_privilege('anon','public.ic_r09_campaigns(uuid,text,jsonb)','execute') or has_table_privilege('authenticated','inner_compass.campaign_reviews','select') or has_table_privilege('authenticated','inner_compass.campaign_review_members','select') then raise exception 'Unexpected direct grants';end if;
 insert into inner_compass.organisations(id,name) values(o,'R09 rollback QA'),(foreign_o,'R09 foreign QA');
 insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(o,p,'QA-1','QA person','{}'),(o,q,'QA-2','QA second','{}'),(foreign_o,z,'QA-3','QA foreign','{}');
 insert into auth.users(id,email,email_confirmed_at) values(h,'r09-'||h||'@example.invalid',now()),(coach,'r09-'||coach||'@example.invalid',now());
 insert into auth.sessions(id,user_id,aal,not_after) values(hs,h,'aal2',now()+interval '1 hour'),(cs,coach,'aal2',now()+interval '1 hour');
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(o,h,'hr_admin',true),(o,coach,'coach',true);
 perform set_config('request.jwt.claim.sub',h::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',h,'aal','aal2','session_id',hs,'is_anonymous',false)::text,true);
 begin perform public.ic_r09_campaigns(foreign_o,'read');raise exception 'cross-org allowed';exception when insufficient_privilege then null;end;
 perform public.ic_r09_campaigns(o,'create',jsonb_build_object('campaign_id',c,'name','Review QA','kind','talent_review','start_date',current_date,'due_date',current_date+30,'criteria','QA criteria'));
 d:=public.ic_r09_campaigns(o,'read');if jsonb_array_length(d->'campaigns')<>1 or jsonb_array_length(d->'people')<>2 then raise exception 'read mismatch';end if;
 begin perform public.ic_r09_campaigns(o,'add_people',jsonb_build_object('campaign_id',c,'person_ids',jsonb_build_array(z)));raise exception 'foreign cohort allowed';exception when insufficient_privilege then null;end;
 d:=public.ic_r09_campaigns(o,'add_people',jsonb_build_object('campaign_id',c,'person_ids',jsonb_build_array(p,q)));if (d->>'affected')::int<>2 then raise exception 'Enrolment mismatch';end if;
 d:=public.ic_r09_campaigns(o,'add_people',jsonb_build_object('campaign_id',c,'person_ids',jsonb_build_array(p)));if (d->>'affected')::int<>0 then raise exception 'Duplicate cohort';end if;
 perform public.ic_r09_campaigns(o,'open',jsonb_build_object('campaign_id',c));
 insert into inner_compass.talent_management_evidence(org_id,id,domain,person_id,track_ref,title,status,owner,review_date,observed_at,source_system,source_ref,validation_state,validated_by,validated_at)
 values(o,ev,'contribution',p,'qa1','QA Project','completed','QA HR',current_date,now()-interval '1 day','QA','qa1','validated',h,now()),
 (o,other_ev,'contribution',q,'qa2','QA Project 2','completed','QA HR',current_date,now()-interval '1 day','QA','qa2','validated',h,now()),
 (o,pending_ev,'contribution',p,'qa3','QA Pending','open','QA HR',current_date,now()-interval '1 day','QA','qa3','pending',null,null);
 d:=public.ic_r09_campaigns(o,'evidence',jsonb_build_object('campaign_id',c,'person_id',p));if jsonb_array_length(d->'sources')<>1 or d->'sources'->0->>'source_key'<>'portfolio:'||ev::text then raise exception 'source scope mismatch';end if;
 begin perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c,'person_id',p,'revision',1,'decision','no_change','rationale','QA'));raise exception 'uncalibrated decision allowed';exception when raise_exception then if SQLERRM='uncalibrated decision allowed' then raise;end if;end;
 begin perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c,'person_id',p,'revision',1,'panel','QA panel','note','QA note','evidence_keys',jsonb_build_array('portfolio:'||other_ev)));raise exception 'foreign person evidence allowed';exception when insufficient_privilege then null;end;
 begin perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c,'person_id',p,'revision',1,'panel','QA panel','note','QA note','evidence_keys',jsonb_build_array('portfolio:'||pending_ev)));raise exception 'pending source allowed';exception when insufficient_privilege then null;end;
 perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c,'person_id',p,'revision',1,'panel','QA panel','note','QA note','evidence_keys',jsonb_build_array('portfolio:'||ev)));
 begin perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c,'person_id',p,'revision',1,'decision','no_change','rationale','QA'));raise exception 'stale revision allowed';exception when serialization_failure then null;end;
 perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c,'person_id',p,'revision',2,'decision','development','rationale','QA decision','action_title','QA action','action_owner','QA owner','action_due',current_date+1));
 begin perform public.ic_r09_campaigns(o,'close',jsonb_build_object('campaign_id',c));raise exception 'premature close allowed';exception when raise_exception then if SQLERRM='premature close allowed' then raise;end if;end;
 perform public.ic_r09_campaigns(o,'complete_action',jsonb_build_object('campaign_id',c,'person_id',p,'revision',3,'outcome','QA follow-up complete','source_key','portfolio:'||ev));
 perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c,'person_id',q,'revision',1,'panel','QA panel','note','Insufficient evidence','evidence_keys','[]'::jsonb));
 begin perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c,'person_id',q,'revision',2,'decision','recommend','rationale','QA'));raise exception 'no evidence recommendation allowed';exception when raise_exception then if SQLERRM='no evidence recommendation allowed' then raise;end if;end;
 perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c,'person_id',q,'revision',2,'decision','defer','rationale','QA defer','action_title','Assess evidence','action_owner','QA owner','action_due',current_date+1));
 perform public.ic_r09_campaigns(o,'complete_action',jsonb_build_object('campaign_id',c,'person_id',q,'revision',3,'outcome','QA follow-up complete'));
 perform public.ic_r09_campaigns(o,'close',jsonb_build_object('campaign_id',c));
 d:=public.ic_r09_campaigns(o,'detail',jsonb_build_object('campaign_id',c));if d->'review'->>'stage'<>'closed' or jsonb_array_length(d->'members')<>2 then raise exception 'Close/detail mismatch';end if;
 select p0.id into prod from inner_compass.products p0 where inner_compass.r01x_external_ready(o,p0.id) order by p0.id limit 1;
 begin perform public.ic_r01_bank(o,'assign',jsonb_build_object('person_id',p,'assignment_id',gen_random_uuid(),'product_id',prod,'campaign_id',c,'due_date',current_date+1));raise exception 'closed cycle assignment allowed';exception when raise_exception then if SQLERRM='closed cycle assignment allowed' then raise;end if;end;

 begin perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c,'person_id',q,'revision',4,'panel','QA panel','note','QA','evidence_keys','[]'::jsonb));raise exception 'closed review mutable';exception when raise_exception then if SQLERRM='closed review mutable' then raise;end if;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',h,'aal','aal1','session_id',hs,'is_anonymous',false)::text,true);
 begin perform public.ic_r09_campaigns(o,'read');raise exception 'AAL1 allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',coach::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',coach,'aal','aal2','session_id',cs,'is_anonymous',false)::text,true);
 begin perform public.ic_r09_campaigns(o,'read');raise exception 'coach allowed';exception when insufficient_privilege then null;end;
 raise notice 'R09 lifecycle, evidence scope, cross-org denial, stale revision, close guard, MFA and role denials passed';
end $$;
select 'PASS R09 rollback-only test' as result;
do $$
declare o uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); hs uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); q uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); c3 uuid:=gen_random_uuid(); c4 uuid:=gen_random_uuid(); l uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); d jsonb; t text; prod text; prod2 text;
begin
 insert into inner_compass.organisations(id,name) values(o,'R09 allocation rollback QA');
 insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(o,p,'QA-1','QA one','{}'),(o,q,'QA-2','QA two','{}');
 insert into auth.users(id,email,email_confirmed_at) values(h,'r09-'||h||'@example.invalid',now());
 insert into auth.sessions(id,user_id,aal,not_after) values(hs,h,'aal2',now()+interval '1 hour');
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(o,h,'hr_admin',true);
 perform set_config('request.jwt.claim.sub',h::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',h,'aal','aal2','session_id',hs,'is_anonymous',false)::text,true);
 select p0.id into prod from inner_compass.products p0 where inner_compass.r01x_external_ready(o,p0.id) order by p0.id limit 1;
 select p0.id into prod2 from inner_compass.products p0 where inner_compass.r01x_external_ready(o,p0.id) and p0.id<>prod order by p0.id limit 1;
 if prod is null or prod2 is null then raise exception 'Existing instrument unavailable';end if;
 perform public.ic_r09_campaigns(o,'create',jsonb_build_object('campaign_id',c,'name','Assessment QA','kind','assessment','start_date',current_date,'due_date',current_date+30,'criteria','QA criteria'));
 perform public.ic_r09_campaigns(o,'add_people',jsonb_build_object('campaign_id',c,'person_ids',jsonb_build_array(p,q)));
 perform public.ic_r09_campaigns(o,'open',jsonb_build_object('campaign_id',c));
 d:=public.ic_r09_campaigns(o,'allocate',jsonb_build_object('campaign_id',c,'person_ids',jsonb_build_array(p,q),'product_id',prod,'due_date',current_date+10));if (d->>'affected')::int<>2 then raise exception 'Allocation mismatch';end if;
 d:=public.ic_r09_campaigns(o,'allocate',jsonb_build_object('campaign_id',c,'person_ids',jsonb_build_array(p,q),'product_id',prod,'due_date',current_date+10));if (d->>'skipped')::int<>2 or (d->>'affected')::int<>0 then raise exception 'Allocation retries not idempotent';end if;
 insert into inner_compass.campaigns(org_id,id,name) values(o,c2,'Existing campaign');
 perform public.ic_r01_bank(o,'assign',jsonb_build_object('person_id',p,'assignment_id',a,'product_id',prod2,'campaign_id',c2,'due_date',current_date+10));
 d:=public.ic_r09_campaigns(o,'adopt',jsonb_build_object('campaign_id',c2,'kind','talent_review','start_date',current_date,'due_date',current_date+30,'criteria','QA criteria'));if (d->>'affected')::int<>1 then raise exception 'Adoption did not link existing assignment';end if;
 perform public.ic_r09_campaigns(o,'open',jsonb_build_object('campaign_id',c2));
 begin perform public.ic_r09_campaigns(o,'allocate',jsonb_build_object('campaign_id',c2,'person_ids',jsonb_build_array(p),'product_id',prod,'due_date',current_date+10));raise exception 'Duplicate outstanding allocation allowed';exception when raise_exception then if SQLERRM='Duplicate outstanding allocation allowed' then raise;end if;end;
 if (select count(*) from inner_compass.assignments where org_id=o)<>3 or (select count(*) from inner_compass.results where org_id=o)<>0 then raise exception 'Unexpected assignments or score creation';end if;
 insert into inner_compass.competency_library(org_id,id,code,name,description,scale_version,active) values(o,l,'C','QA capability','QA','v1',true);
 insert into inner_compass.competency_role_requirements(org_id,role_ref,competency_id,required_level,critical) values(o,'Next role',l,4,true);
 insert into inner_compass.competency_observations(org_id,person_id,competency_id,observed_level,scale_version,observed_at,source_system,source_ref,validation_state,validated_by,validated_at)
 values(o,p,l,3,'v1',now()-interval '1 day','QA','qaobs','validated',h,now());
 perform public.ic_r09_campaigns(o,'create',jsonb_build_object('campaign_id',c3,'name','Promotion QA','kind','promotion','target_ref','Next role','start_date',current_date,'due_date',current_date+30,'criteria','QA criteria'));
 perform public.ic_r09_campaigns(o,'add_people',jsonb_build_object('campaign_id',c3,'person_ids',jsonb_build_array(p)));
 perform public.ic_r09_campaigns(o,'open',jsonb_build_object('campaign_id',c3));
 d:=public.ic_r09_campaigns(o,'evidence',jsonb_build_object('campaign_id',c3,'person_id',p));if d->'role_requirements'->0->>'required_level'<>'4' or d->'role_requirements'->0->>'observed_level'<>'3' then raise exception 'Role requirement evidence mismatch';end if;
 t:=d->'sources'->0->>'source_key';
 perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c3,'person_id',p,'revision',1,'panel','QA','note','Human review','evidence_keys',jsonb_build_array(t)));
 update inner_compass.competency_role_requirements set required_level=5 where org_id=o and role_ref='Next role';
 begin perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c3,'person_id',p,'revision',2,'decision','recommend','rationale','Recommend further consideration','action_title','Review next role','action_owner','QA HR','action_due',current_date+1));raise exception 'role target drift allowed';exception when raise_exception then if SQLERRM='role target drift allowed' then raise;end if;end;
 perform public.ic_r09_campaigns(o,'calibrate',jsonb_build_object('campaign_id',c3,'person_id',p,'revision',2,'panel','QA','note','Recalibrated updated target','evidence_keys',jsonb_build_array(t)));
 perform public.ic_r09_campaigns(o,'decide',jsonb_build_object('campaign_id',c3,'person_id',p,'revision',3,'decision','recommend','rationale','Recommend further consideration','action_title','Review next role','action_owner','QA HR','action_due',current_date+1));
 if (select career from inner_compass.people where org_id=o and id=p)<>'{}'::jsonb or exists(select 1 from inner_compass.succession_nominations where org_id=o) then raise exception 'Review changed workforce or succession';end if;
 perform public.ic_r09_campaigns(o,'create',jsonb_build_object('campaign_id',c4,'name','Succession QA','kind','succession','start_date',current_date,'due_date',current_date+30,'criteria','QA criteria'));
 perform public.ic_r09_campaigns(o,'add_people',jsonb_build_object('campaign_id',c4,'person_ids',jsonb_build_array(p)));
 perform public.ic_r09_campaigns(o,'open',jsonb_build_object('campaign_id',c4));
 raise notice 'PASS: existing assessment cohort, allocation idempotence, duplicate prevention, promotion evidence, no workforce/score changes, succession cycle';
end $$;
select 'PASS: R09 review lifecycle, assessment allocation, promotion and succession tests (rollback only)' result;
