-- Manual, separately authorised bootstrap only. NOT a migration.
-- Replace both placeholder values after named-user and role approval.
-- Run under authorised database administration, never as an impersonated user.
do $bootstrap$
declare o constant uuid:='10000000-0000-4000-8000-000000000001'; approved_email constant text:='REPLACE_WITH_APPROVED_VERIFIED_EMAIL'; approval_ref constant text:='REPLACE_WITH_APPROVAL_REFERENCE'; u uuid;
begin
 if approved_email like 'REPLACE_%' or approval_ref like 'REPLACE_%' then raise exception 'Named account and recorded approval required';end if;
 perform pg_advisory_xact_lock(hashtext('r051-transport-bootstrap'));
 if not exists(select 1 from inner_compass.organisations where id=o and name='Transport Group') or not exists(select 1 from inner_compass.people where org_id=o) or exists(select 1 from inner_compass.people where org_id=o and career->>'synthetic' is distinct from 'true') then raise exception 'Transport isolation guard';end if;
 if exists(select 1 from inner_compass.user_memberships where org_id=o) then raise exception 'Already provisioned; use Account Management';end if;
 select id into strict u from auth.users where lower(email)=lower(trim(approved_email)) and email_confirmed_at is not null;
 if not exists(select 1 from auth.mfa_factors where user_id=u and status='verified' and factor_type='totp') then raise exception 'Verified authenticator required';end if;
 insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(o,u,'system_admin',true),(o,u,'hr_admin',true);
 insert into inner_compass.audit_events(org_id,event_type,details) values(o,'r051_explicit_admin_bootstrap',jsonb_build_object('actor_type','authorised_database_administration','user_id',u,'roles',jsonb_build_array('system_admin','hr_admin'),'approval_reference',approval_ref));
end $bootstrap$;
