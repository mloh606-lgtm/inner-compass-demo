do $$
declare oa uuid:=gen_random_uuid(); ob uuid:=gen_random_uuid(); ua uuid:=gen_random_uuid(); ub uuid:=gen_random_uuid(); sa uuid:=gen_random_uuid(); sb uuid:=gen_random_uuid(); pa uuid:=gen_random_uuid(); d jsonb; env jsonb; mid uuid; obs uuid;
begin
 if has_function_privilege('anon','public.ic_r03_management(uuid,text,jsonb)','execute') or has_table_privilege('authenticated','inner_compass.competency_assessment_mappings','select') then raise exception 'ACL failure';end if;
 insert into auth.users(id,email,email_confirmed_at) values(ua,'r03-'||ua||'@example.invalid',now()),(ub,'r03-'||ub||'@example.invalid',now());
 insert into auth.sessions(id,user_id,aal,not_after) values(sa,ua,'aal2',now()+interval '1 day'),(sb,ub,'aal2',now()+interval '1 day');
 insert into inner_compass.organisations(id,name) values(oa,'R03 rollback A'),(ob,'R03 rollback B');
 insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(oa,pa,'R03-A','Test A','{"department":"Engineering","position":"Engineer"}');
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(oa,ua,'hr_admin',true),(oa,ub,'hr_admin',true);
 perform set_config('request.jwt.claim.sub',ua::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',sa,'is_anonymous',false)::text,true);
 env:=jsonb_build_object('schema','ic.talent.exchange.v2','org_id',oa,'records',jsonb_build_array(
 jsonb_build_object('kind','scale','scale_version','R03-V1','level_1','Awareness','level_2','Guided','level_3','Independent','level_4','Advanced','level_5','Expert'),
 jsonb_build_object('kind','competency','code','R03-C','name','Engineering competency','scale_version','R03-V1'),
 jsonb_build_object('kind','role','competency_code','R03-C','role_ref','Engineer','required_level',3),
 jsonb_build_object('kind','team','competency_code','R03-C','team_ref','Engineering','required_level',3,'required_depth',1),
 jsonb_build_object('kind','observation','competency_code','R03-C','person_id',pa,'observed_level',3,'scale_version','R03-V1','observed_at',now(),'source_system','review','source_ref','e1'),
 jsonb_build_object('kind','mapping','competency_code','R03-C','product_id','vorse','assessment_version','TEST','source_dimension','TEST','mapping_version','1','rationale','Test correspondence only','source_ref','test method')));
 if (public.ic_r03_management(oa,'preview',env)->>'records')::int<>6 then raise exception 'Preview count';end if;
 if exists(select 1 from inner_compass.competency_scale_definitions where org_id=oa) or exists(select 1 from inner_compass.competency_library where org_id=oa) then raise exception 'Preview persisted';end if;
 perform public.ic_r03_management(oa,'import',env);perform public.ic_r03_management(oa,'import',env);
 d:=public.ic_r03_management(oa,'read','{}');
 if jsonb_array_length(d->'mappings')<>1 or jsonb_array_length(d->'scales')<>1 or jsonb_array_length(d->'observations')<>1 or d->'mappings'->0->>'validation_state'<>'pending' then raise exception 'Replay/validation';end if;
 mid:=(d->'mappings'->0->>'id')::uuid;obs:=(d->'observations'->0->>'id')::uuid;
 begin perform public.ic_r03_management(oa,'validate',jsonb_build_object('kind','mapping','id',mid,'state','validated'));raise exception 'Self approval allowed';exception when raise_exception then if sqlerrm<>'Pending mapping not found or independent reviewer required' then raise;end if;end;
 begin perform public.ic_r03_management(oa,'import',jsonb_set(env,'{records,0,level_1}','"Changed"'));raise exception 'Scale changed';exception when raise_exception then if sqlerrm<>'Scale version is immutable; register a new version' then raise;end if;end;
 begin perform public.ic_r03_management(oa,'import',jsonb_set(env,'{records,5,rationale}','"Changed"'));raise exception 'Mapping changed';exception when raise_exception then if sqlerrm<>'Mapping version conflict; register a new version' then raise;end if;end;
 begin perform public.ic_r03_management(ob,'read','{}');raise exception 'Cross-org allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',ub::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ub,'aal','aal2','session_id',sb,'is_anonymous',false)::text,true);
 perform public.ic_r03_management(oa,'validate',jsonb_build_object('kind','mapping','id',mid,'state','validated'));
 perform public.ic_r03_management(oa,'validate',jsonb_build_object('kind','observation','id',obs,'state','validated'));
 d:=public.ic_r03_management(oa,'read','{}');
 if d->'mappings'->0->>'validation_state'<>'validated' or (d->'coverage'->0->>'coverage_pct')::numeric<>100 then raise exception 'Review/coverage';end if;
 env:=jsonb_build_object('schema','ic.talent.exchange.v2','org_id',oa,'records',jsonb_build_array(jsonb_build_object('kind','evidence','domain','development','person_id',pa,'track_ref','r05:R03-C:coaching:TEST','title','Test plan','status','open','owner','Test owner','review_date','2027-01-31','observed_at',now()-interval '1 day','source_system','R05-ROLLBACK','source_ref','test1')));
 perform public.ic_r03_management(oa,'preview',env);
 if exists(select 1 from inner_compass.talent_management_evidence where org_id=oa) then raise exception 'Preview persisted';end if;
 perform public.ic_r03_management(oa,'import',env);perform public.ic_r03_management(oa,'import',env);
 d:=public.ic_r03_management(oa,'read','{}');
 if jsonb_array_length(d->'evidence')<>1 or d->'evidence'->0->>'validation_state'<>'pending' then raise exception 'Plan replay/pending';end if;
 perform public.ic_r03_management(oa,'validate',jsonb_build_object('kind','evidence','id',d->'evidence'->0->>'id','state','validated'));
 d:=public.ic_r03_management(oa,'read','{}');
 if d->'evidence'->0->>'track_ref'<>'r05:R03-C:coaching:TEST' or d->'evidence'->0->>'validation_state'<>'validated' then raise exception 'Plan validation or stable reference';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',ub,'aal','aal1','session_id',sb,'is_anonymous',false)::text,true);
 begin perform public.ic_r03_management(oa,'read','{}');raise exception 'AAL1 allowed';exception when insufficient_privilege then null;end;
end $$;
select 'PASS: R03 security and R05 stable plan reference, preview, replay, pending validation, review, MFA and tenant denial' as result;
