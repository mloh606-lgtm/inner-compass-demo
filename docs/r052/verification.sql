do $test$
declare t constant uuid:='10000000-0000-4000-8000-000000000001'; n constant uuid:='4b43d8a8-7d56-440a-bade-c71f67d07c76'; u uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); d jsonb; p uuid; a uuid;
begin
 if has_function_privilege('anon','public.ic_r052_workspace(uuid,text,uuid,jsonb)','EXECUTE') or has_function_privilege('service_role','public.ic_sandbox_poc(text,text,uuid,jsonb)','EXECUTE') or has_function_privilege('service_role','public.ic_sandbox_snapshot()','EXECUTE') then raise exception 'Legacy/anonymous access not retired';end if;
 insert into auth.users(id,email,email_confirmed_at) values(u,'r052-'||u||'@example.invalid',now());
 insert into auth.sessions(id,user_id,aal,not_after) values(s,u,'aal2',now()+interval '1 day');
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal2','session_id',s,'is_anonymous',false)::text,true);
 if public.ic_r052_workspace(null,'organisations')<>'[]'::jsonb then raise exception 'Unexpected memberships';end if;
 begin perform public.ic_r052_workspace(t,'read');raise exception 'Nonmember allowed';exception when insufficient_privilege then null;end;
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(t,u,'system_admin',true);
 d:=public.ic_r052_workspace(t,'read');
 if jsonb_array_length(d->'snapshot'->'people')<>0 then raise exception 'System admin implicit HR access';end if;
 begin perform public.ic_r052_workspace(t,'professional');raise exception 'System admin private access';exception when insufficient_privilege then null;end;
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(t,u,'hr_admin',true);
 d:=public.ic_r052_workspace(t,'read');if jsonb_array_length(d->'snapshot'->'people')<>24 then raise exception 'Wrong Transport candidate count';end if;
 d:=public.ic_r052_workspace(t,'professional');if jsonb_array_length(d->'snapshot'->'people')<>24 then raise exception 'Professional access failed';end if;
 begin perform public.ic_r052_workspace(n,'read');raise exception 'Cross tenant read';exception when insufficient_privilege then null;end;
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(n,u,'hr_admin',true);
 d:=public.ic_r052_workspace(n,'read');if exists(select 1 from jsonb_array_elements(d->'snapshot'->'people') x join inner_compass.people p on p.id=(x->>'id')::uuid where p.org_id<>n) then raise exception 'Cross-tenant data';end if;
 d:=public.ic_r052_workspace(n,'self');if jsonb_array_length(d->'snapshot'->'people')<>0 then raise exception 'HR impersonation';end if;
 begin perform public.ic_r052_workspace(n,'submit');raise exception 'Non-native write accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal1','session_id',s,'is_anonymous',false)::text,true);
 if public.ic_r052_workspace(null,'organisations')<>'[]'::jsonb then raise exception 'MFA organisation leak';end if;
 begin perform public.ic_r052_workspace(t,'read');raise exception 'MFA bypass';exception when insufficient_privilege then null;end;
end $test$;
select 'PASS: legacy anonymous path retired; explicit roles, Transport snapshot/professional, cross-tenant, MFA, real organisation read and self-service impersonation denied' result;
