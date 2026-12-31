-- Synthetic identities and sessions only, transaction-local claims, no real user impersonation.
-- All fixture rows including auth.users/sessions are rolled back.
do $$
declare oa uuid:=gen_random_uuid(); ob uuid:=gen_random_uuid(); ua uuid:=gen_random_uuid(); ub uuid:=gen_random_uuid(); sa uuid:=gen_random_uuid(); sb uuid:=gen_random_uuid(); person uuid:=gen_random_uuid(); ea text:='am01-'||ua||'@example.invalid'; eb text:='am01-'||ub||'@example.invalid'; claims_old text:=current_setting('request.jwt.claims',true); sub_old text:=current_setting('request.jwt.claim.sub',true); r jsonb;
begin
 if has_function_privilege('anon','public.ic6_account_action(uuid,uuid,text,text)','execute') or not has_function_privilege('authenticated','public.ic6_account_action(uuid,uuid,text,text)','execute') or has_function_privilege('authenticated','inner_compass.am01_lock_admin(uuid)','execute') or has_table_privilege('authenticated','inner_compass.account_lifecycle','select') then raise exception 'Unexpected grants';end if;
 begin
  insert into auth.users(id,email,email_confirmed_at) values(ua,ea,now()),(ub,eb,now());
  insert into auth.sessions(id,user_id,aal,not_after) values(sa,ua,'aal2',now()+interval '1 day'),(sb,ub,'aal2',now()+interval '1 day');
  insert into inner_compass.organisations(id,name) values(oa,'AM01 transaction A'),(ob,'AM01 transaction B');
  insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(oa,person,'AM01-TEST','AM01 transaction person','{}');
  insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(oa,ua,'system_admin',true),(oa,ub,'hr_admin',true),(oa,ub,'coach',true),(ob,ub,'hr_admin',true);
  insert into inner_compass.candidate_access(org_id,user_id,access_role,person_id) values(oa,ub,'coach',person);
  perform set_config('request.jwt.claim.sub',ua::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',sa,'is_anonymous',false)::text,true);
  if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=oa and m.access_role='system_admin') then raise exception 'Synthetic admin session rejected';end if;
  begin perform public.ic6_account_action(oa,ua,'suspend','Self test');raise exception 'UNEXPECTED_SELF';exception when others then if sqlerrm<>'You cannot suspend, remove or reactivate your own account' then raise;end if;end;
  begin perform inner_compass.am01_assert_other_admin(oa,ua);raise exception 'UNEXPECTED_LAST';exception when others then if sqlerrm<>'Cannot disable the last active system administrator' then raise;end if;end;
  begin perform public.ic6_set_membership(oa,ea,'system_admin',false);raise exception 'UNEXPECTED_SELF_ADMIN';exception when others then if sqlerrm<>'You cannot change your own system administrator role' then raise;end if;end;
  begin perform public.ic6_account_action(ob,ub,'suspend','Wrong tenant');raise exception 'UNEXPECTED_SCOPE';exception when insufficient_privilege then null;end;
  perform public.ic6_set_membership(oa,eb,'system_admin',true);
  if not exists(select 1 from inner_compass.user_memberships where org_id=oa and user_id=ub and access_role='system_admin' and active) then raise exception 'Administrator appointment failed';end if;
  r:=public.ic6_account_action(oa,ub,'suspend','Temporary test suspension');
  if r->>'state'<>'suspended' or (select count(*) from inner_compass.user_memberships where org_id=oa and user_id=ub and active)<>3 or not exists(select 1 from inner_compass.candidate_access where org_id=oa and user_id=ub and person_id=person) then raise exception 'Suspension lost permissions';end if;
  if exists(select 1 from jsonb_array_elements(inner_compass.admin_memberships(oa)->'memberships') x where x->>'user_id'=ub::text and (x->>'active')::boolean) then raise exception 'Register depicts suspended role active';end if;
  begin perform public.ic6_set_membership(oa,eb,'employee',true);raise exception 'UNEXPECTED_ROLE';exception when others then if sqlerrm<>'Reactivate or remove the suspended account before changing roles' then raise;end if;end;
  begin perform public.ic6_set_candidate_access(oa,ub,'coach',person,true);raise exception 'UNEXPECTED_GRANT';exception when others then if sqlerrm<>'Account not active' then raise;end if;end;
  perform set_config('request.jwt.claim.sub',ub::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ub,'aal','aal2','session_id',sb,'is_anonymous',false)::text,true);
  if exists(select 1 from inner_compass.authorised_memberships() where org_id=oa) or not exists(select 1 from inner_compass.authorised_memberships() where org_id=ob and access_role='hr_admin') or inner_compass.can_access_candidate(oa,person,'coach') then raise exception 'Suspended access or cross-organisation failure';end if;
  begin perform public.ic_r01_bank(oa,'read','{}');raise exception 'UNEXPECTED_BANK';exception when insufficient_privilege then null;end;
  if public.ic_r01_bank(ob,'read','{}')->'organisation'->>'id'<>ob::text then raise exception 'Other organisation access lost';end if;
  begin perform public.ic6_account_action(oa,ua,'remove','Suspended admin test');raise exception 'UNEXPECTED_ADMIN';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',ua::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',sa,'is_anonymous',false)::text,true);
  perform public.ic6_account_action(oa,ub,'reactivate','End temporary suspension');
  perform public.ic6_set_membership(oa,eb,'system_admin',false);
  perform set_config('request.jwt.claim.sub',ub::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ub,'aal','aal2','session_id',sb,'is_anonymous',false)::text,true);
  if not inner_compass.can_access_candidate(oa,person,'coach') or not exists(select 1 from inner_compass.authorised_memberships() where org_id=oa and access_role='hr_admin') or exists(select 1 from inner_compass.authorised_memberships() where org_id=oa and access_role='system_admin') then raise exception 'Reactivation or admin-only revocation failed';end if;
  perform set_config('request.jwt.claim.sub',ua::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',sa,'is_anonymous',false)::text,true);
  insert into inner_compass.invitation_requests(org_id,email,access_role,requested_by) values(oa,eb,'employee',ua);
  r:=public.ic6_account_action(oa,ub,'remove','End organisation access');
  if r->>'state'<>'removed' or exists(select 1 from inner_compass.user_memberships where org_id=oa and user_id=ub and active) or exists(select 1 from inner_compass.candidate_access where org_id=oa and user_id=ub) or exists(select 1 from inner_compass.invitation_requests where org_id=oa and email=eb and status<>'cancelled') or not exists(select 1 from auth.users where id=ub) or not exists(select 1 from auth.sessions where id=sb) then raise exception 'Removal or shared identity preservation failed';end if;
  if not exists(select 1 from inner_compass.people where org_id=oa and id=person) then raise exception 'Historical candidate affected';end if;
  begin perform public.ic6_account_action(oa,ub,'reactivate','Invalid removal reversal');raise exception 'UNEXPECTED_REACTIVATE';exception when others then if sqlerrm<>'Only a suspended account can be reactivated' then raise;end if;end;
  perform public.ic6_set_membership(oa,eb,'employee',true);
  if (select count(*) from inner_compass.user_memberships where org_id=oa and user_id=ub and active)<>1 or not exists(select 1 from inner_compass.user_memberships where org_id=oa and user_id=ub and access_role='employee' and active) or exists(select 1 from inner_compass.candidate_access where org_id=oa and user_id=ub) then raise exception 'Re-enrolment restored historical rights';end if;
  if (select count(*) from inner_compass.audit_events where org_id=oa and event_type in ('account_suspended','account_reactivated','account_removed','account_reenrolled'))<>4 then raise exception 'Lifecycle audit incomplete';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',ua,'aal','aal2','session_id',gen_random_uuid(),'is_anonymous',false)::text,true);
  if exists(select 1 from inner_compass.authorised_memberships()) then raise exception 'Nonexistent session accepted';end if;
  raise exception using errcode='ZAM01',message='Rollback synthetic fixtures';
 exception when sqlstate 'ZAM01' then null;
 end;
 perform set_config('request.jwt.claims',coalesce(claims_old,''),true);perform set_config('request.jwt.claim.sub',coalesce(sub_old,''),true);
 if exists(select 1 from auth.users where id in (ua,ub)) or exists(select 1 from auth.sessions where id in (sa,sb)) or exists(select 1 from inner_compass.organisations where id in (oa,ob)) then raise exception 'Fixture persisted';end if;
end $$;
select 'PASS: admin appointment/revocation, self and last-admin protection, suspension and reactivation, unchanged grants, server denial with unchanged JWT, cross-org isolation, removal, invitation cancellation, shared auth preservation, explicit re-enrolment, audit and fixture rollback' as verification;
