-- Execute with management.sql in one rollback-only transaction before release.
do $$
declare oa uuid:=gen_random_uuid(); ob uuid:=gen_random_uuid(); ua uuid:=gen_random_uuid(); sa uuid:=gen_random_uuid(); pa uuid:=gen_random_uuid(); pb uuid:=gen_random_uuid(); env jsonb; d jsonb; oid uuid; n int;
begin
 if has_function_privilege('anon','public.ic_r02_management(uuid,text,jsonb)','execute') or not has_function_privilege('authenticated','public.ic_r02_management(uuid,text,jsonb)','execute') or has_table_privilege('authenticated','inner_compass.talent_management_evidence','select') then raise exception 'ACL failure'; end if;
 insert into auth.users(id,email,email_confirmed_at) values(ua,'r02-'||ua||'@example.invalid',now());
 insert into auth.sessions(id,user_id,aal,not_after) values(sa,ua,'aal2',now()+interval '1 day');
 insert into inner_compass.organisations(id,name) values(oa,'R02 rollback A'),(ob,'R02 rollback B');
 insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(oa,pa,'R02-A','Test A','{"department":"Engineering","position":"Engineer"}'),(ob,pb,'R02-B','Test B','{}');
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(oa,ua,'hr_admin',true);
 perform set_config('request.jwt.claim.sub',ua::text,true); perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',sa,'is_anonymous',false)::text,true);
 if jsonb_array_length(public.ic_r02_management(null,'organisations','{}'))<>1 then raise exception 'Organisations failure'; end if;
 begin perform public.ic_r02_management(ob,'read','{}'); raise exception 'Cross-org read succeeded'; exception when insufficient_privilege then null; end;
 env:=jsonb_build_object('schema','ic.talent.exchange.v1','org_id',oa,'records',jsonb_build_array(
 jsonb_build_object('kind','competency','code','ENG','name','Engineering','scale_version','v1'),
 jsonb_build_object('kind','team','competency_code','ENG','team_ref','Engineering','required_level',4,'required_depth',2,'critical',true),
 jsonb_build_object('kind','role','competency_code','ENG','role_ref','Engineer','required_level',4),
 jsonb_build_object('kind','observation','competency_code','ENG','person_id',pa,'observed_level',4,'scale_version','v1','observed_at',now(),'source_system','test','source_ref','obs01'),
 jsonb_build_object('kind','evidence','domain','development','person_id',pa,'track_ref','dev01','title','Test coaching','status','completed','owner','Test owner','review_date',current_date,'observed_at',now(),'source_system','test','source_ref','dev01','baseline',2,'latest',4,'unit','level')
 ));
 if (public.ic_r02_management(oa,'preview',env)->>'records')::int<>5 then raise exception 'Preview count'; end if;
 if exists(select 1 from inner_compass.competency_library where org_id=oa) then raise exception 'Preview persisted'; end if;
 perform public.ic_r02_management(oa,'import',env);perform public.ic_r02_management(oa,'import',env);
 d:=public.ic_r02_management(oa,'read','{}');
 if jsonb_array_length(d->'observations')<>1 or jsonb_array_length(d->'evidence')<>1 or d->'coverage'->0->>'coverage_pct' is not null then raise exception 'Idempotency or unvalidated coverage'; end if;
 oid:=(d->'observations'->0->>'id')::uuid;
 perform public.ic_r02_management(oa,'validate',jsonb_build_object('kind','observation','id',oid,'state','validated'));
 d:=public.ic_r02_management(oa,'read','{}');
 if (d->'coverage'->0->>'coverage_pct')::numeric<>50 or (d->'coverage'->0->>'confirmed_shortfall')::int<>1 then raise exception 'Coverage calculation'; end if;
 oid:=(d->'evidence'->0->>'id')::uuid;
 perform public.ic_r02_management(oa,'validate',jsonb_build_object('kind','evidence','id',oid,'state','validated'));
 begin perform public.ic_r02_management(oa,'validate',jsonb_build_object('kind','evidence','id',oid,'state','rejected')); raise exception 'Unexpected review override'; exception when raise_exception then if sqlerrm<>'Pending record not found' then raise; end if; end;
 begin perform public.ic_r02_management(oa,'import',jsonb_set(env,'{records,3,person_id}',to_jsonb(pb)));raise exception 'Unexpected foreign person';exception when foreign_key_violation then null;end;
 begin perform public.ic_r02_management(oa,'import',jsonb_set(env,'{records,3,observed_level}','5'));raise exception 'Unexpected source overwrite';exception when raise_exception then if sqlerrm<>'Conflicting observation source' then raise;end if;end;
 begin perform public.ic_r02_management(oa,'import',jsonb_set(env,'{records,0,scale_version}','"v2"'));raise exception 'Unexpected scale overwrite';exception when raise_exception then if sqlerrm<>'Scale version cannot be overwritten; use a new competency code' then raise;end if;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal1','session_id',sa,'is_anonymous',false)::text,true);
 begin perform public.ic_r02_management(oa,'read','{}');raise exception 'AAL1 allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',gen_random_uuid(),'is_anonymous',false)::text,true);
 begin perform public.ic_r02_management(oa,'read','{}');raise exception 'Invalid session allowed';exception when insufficient_privilege then null;end;
end $$;
select 'PASS: ACL, tenant, preview, duplicate, pending, coverage, validation, foreign person, source conflict, scale integrity, MFA and session denial' as result;
