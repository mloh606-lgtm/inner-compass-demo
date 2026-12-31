-- AM01: Inner Compass organisation access, not the shared authentication account.
-- No changes to auth.users, auth.sessions or any other application's memberships.
create table inner_compass.account_lifecycle (
 org_id uuid not null references inner_compass.organisations(id),
 user_id uuid not null references auth.users(id) on delete cascade,
 state text not null check(state in ('active','suspended','removed')),
 reason text not null check(length(trim(reason)) between 1 and 500),
 changed_at timestamptz not null default now(),
 changed_by uuid not null,
 primary key(org_id,user_id)
);
alter table inner_compass.account_lifecycle enable row level security;
revoke all on table inner_compass.account_lifecycle from public,anon,authenticated,service_role;

-- Existing central authorization entrypoint. Suspended/removed roles are denied on
-- every server-side call, even when the browser still holds the same valid JWT.
create or replace function inner_compass.authorised_memberships()
returns table(org_id uuid,access_role text)
language sql stable security definer set search_path='' as $$
 select m.org_id,m.access_role
 from inner_compass.user_memberships m
 left join inner_compass.account_lifecycle l on l.org_id=m.org_id and l.user_id=m.user_id
 where m.user_id=(select auth.uid()) and m.active and coalesce(l.state,'active')='active'
 and coalesce(auth.jwt()->>'aal','')='aal2' and coalesce(auth.jwt()->>'is_anonymous','false')='false'
 and exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now()))
$$;

-- Internal helpers are invoker-only, not client callable. Serialize organisation
-- administration before rechecking the actor's current authority.
create function inner_compass.am01_lock_admin(p_org uuid)
returns void language plpgsql set search_path='' as $$
begin
 if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='system_admin') then raise exception 'Access denied' using errcode='42501';end if;
 perform 1 from inner_compass.organisations where id=p_org for update;
 if not found or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='system_admin') then raise exception 'Access denied' using errcode='42501';end if;
end $$;
revoke all on function inner_compass.am01_lock_admin(uuid) from public,anon,authenticated,service_role;

create function inner_compass.am01_assert_other_admin(p_org uuid,p_user uuid)
returns void language plpgsql set search_path='' as $$
begin
 if exists(select 1 from inner_compass.user_memberships m left join inner_compass.account_lifecycle l on l.org_id=m.org_id and l.user_id=m.user_id where m.org_id=p_org and m.user_id=p_user and m.active and m.access_role='system_admin' and coalesce(l.state,'active')='active')
 and not exists(select 1 from inner_compass.user_memberships m left join inner_compass.account_lifecycle l on l.org_id=m.org_id and l.user_id=m.user_id where m.org_id=p_org and m.user_id<>p_user and m.active and m.access_role='system_admin' and coalesce(l.state,'active')='active') then raise exception 'Cannot disable the last active system administrator';end if;
end $$;
revoke all on function inner_compass.am01_assert_other_admin(uuid,uuid) from public,anon,authenticated,service_role;

create function inner_compass.am01_account_action(p_org uuid,p_user uuid,p_action text,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare prior text; next_state text; role_count integer:=0; grant_count integer:=0; invite_count integer:=0; v_email text; actor uuid:=auth.uid();
begin
 perform inner_compass.am01_lock_admin(p_org);
 if p_action is null or p_action not in ('suspend','reactivate','remove') or p_user is null or p_reason is null or length(trim(p_reason)) not between 1 and 500 then raise exception 'Action and reason required';end if;
 if p_user=actor then raise exception 'You cannot suspend, remove or reactivate your own account';end if;
 if not exists(select 1 from inner_compass.user_memberships where org_id=p_org and user_id=p_user) then raise exception 'Account not found in selected organisation';end if;
 select coalesce((select state from inner_compass.account_lifecycle where org_id=p_org and user_id=p_user),'active') into prior;
 if p_action='suspend' then
  if prior<>'active' then raise exception 'Only an active account can be suspended';end if;
  if not exists(select 1 from inner_compass.user_memberships where org_id=p_org and user_id=p_user and active) then raise exception 'No active roles to suspend';end if;
  perform inner_compass.am01_assert_other_admin(p_org,p_user);next_state:='suspended';
 elsif p_action='reactivate' then
  if prior<>'suspended' then raise exception 'Only a suspended account can be reactivated';end if;
  next_state:='active';
 else
  if prior='removed' then raise exception 'Account already removed';end if;
  perform inner_compass.am01_assert_other_admin(p_org,p_user);next_state:='removed';
  update inner_compass.user_memberships set active=false where org_id=p_org and user_id=p_user and active;
  get diagnostics role_count=row_count;
  delete from inner_compass.candidate_access where org_id=p_org and user_id=p_user;
  get diagnostics grant_count=row_count;
  select u.email into v_email from auth.users u where u.id=p_user;
  update inner_compass.invitation_requests i set status='cancelled' where i.org_id=p_org and lower(i.email)=lower(v_email) and i.status in ('pending','sent');
  get diagnostics invite_count=row_count;
 end if;
 insert into inner_compass.account_lifecycle(org_id,user_id,state,reason,changed_by) values(p_org,p_user,next_state,trim(p_reason),actor)
 on conflict(org_id,user_id) do update set state=excluded.state,reason=excluded.reason,changed_by=excluded.changed_by,changed_at=now();
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'account_'||case p_action when 'suspend' then 'suspended' when 'reactivate' then 'reactivated' else 'removed' end,jsonb_build_object('actor',actor,'user_id',p_user,'from',prior,'to',next_state,'reason',trim(p_reason),'roles_revoked',role_count,'grants_removed',grant_count,'invitations_cancelled',invite_count));
 return jsonb_build_object('user_id',p_user,'state',next_state,'roles_revoked',role_count,'grants_removed',grant_count);
end $$;
revoke all on function inner_compass.am01_account_action(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function inner_compass.am01_account_action(uuid,uuid,text,text) to authenticated;

create function public.ic6_account_action(p_org uuid,p_user uuid,p_action text,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$
 select inner_compass.am01_account_action(p_org,p_user,p_action,p_reason);
$$;
revoke all on function public.ic6_account_action(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.ic6_account_action(uuid,uuid,text,text) to authenticated;

-- Existing role administration remains backwards compatible, with the new
-- system-admin option and a deliberate fresh appointment for removed accounts.
create or replace function inner_compass.set_membership(p_org uuid,p_email text,p_role text,p_active boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_user uuid; lifecycle text; actor uuid:=auth.uid();
begin
 perform inner_compass.am01_lock_admin(p_org);
 if p_role is null or p_role not in ('system_admin','hr_admin','assessor','coach','employee') or p_active is null then raise exception 'Unsupported role appointment';end if;
 select id into strict v_user from auth.users where lower(email)=lower(trim(p_email)) and email_confirmed_at is not null;
 if p_role='system_admin' and v_user=actor then raise exception 'You cannot change your own system administrator role';end if;
 select coalesce((select state from inner_compass.account_lifecycle where org_id=p_org and user_id=v_user),'active') into lifecycle;
 if lifecycle='suspended' then raise exception 'Reactivate or remove the suspended account before changing roles';end if;
 if lifecycle='removed' and not p_active then raise exception 'Account removed; no active role';end if;
 if p_active then
  if lifecycle='removed' then
   -- Re-enrol only the explicitly appointed role. No previous grants restored.
   update inner_compass.user_memberships set active=false where org_id=p_org and user_id=v_user and active;
   delete from inner_compass.candidate_access where org_id=p_org and user_id=v_user;
   update inner_compass.account_lifecycle set state='active',reason='Explicit new role appointment after removal',changed_by=actor,changed_at=now() where org_id=p_org and user_id=v_user;
   insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'account_reenrolled',jsonb_build_object('actor',actor,'user_id',v_user,'role',p_role));
  end if;
  insert into inner_compass.user_memberships(org_id,user_id,access_role,active) values(p_org,v_user,p_role,true) on conflict(org_id,user_id,access_role) do update set active=true;
 else
  if p_role='system_admin' then perform inner_compass.am01_assert_other_admin(p_org,v_user);end if;
  update inner_compass.user_memberships set active=false where org_id=p_org and user_id=v_user and access_role=p_role;
  if not found then raise exception 'Membership not found';end if;
  delete from inner_compass.candidate_access where org_id=p_org and user_id=v_user and access_role=p_role;
 end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,case when p_active then 'role_appointed' else 'role_revoked' end,jsonb_build_object('actor',actor,'user_id',v_user,'role',p_role));
 return jsonb_build_object('user_id',v_user,'role',p_role,'active',p_active);
exception when no_data_found then raise exception 'Verified account not found';when too_many_rows then raise exception 'Account identity ambiguous';
end $$;

create or replace function inner_compass.admin_memberships(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='system_admin') then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object('organisation',(select jsonb_build_object('id',o.id,'name',o.name) from inner_compass.organisations o where o.id=p_org),'actor_id',auth.uid(),
 'memberships',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',u.email,'role',m.access_role,'active',m.active and coalesce(l.state,'active')='active','role_active',m.active,'account_state',coalesce(l.state,'active'),'changed_at',l.changed_at,'reason',l.reason,'created_at',m.created_at) order by u.email,m.access_role) from inner_compass.user_memberships m join auth.users u on u.id=m.user_id left join inner_compass.account_lifecycle l on l.org_id=m.org_id and l.user_id=m.user_id where m.org_id=p_org),'[]'::jsonb));
end $$;

CREATE OR REPLACE FUNCTION inner_compass.set_candidate_access(p_org uuid, p_user uuid, p_role text, p_person uuid, p_active boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
perform inner_compass.am01_lock_admin(p_org);
if exists(select 1 from inner_compass.account_lifecycle l where l.org_id=p_org and l.user_id=p_user and l.state<>'active') then raise exception 'Account not active';end if;
if p_role is null or p_role not in ('assessor','coach','employee') or p_active is null then raise exception 'Invalid role or action'; end if;
perform 1 from inner_compass.user_memberships m where m.org_id=p_org and m.user_id=p_user and m.access_role=p_role and m.active for update;
if not found then raise exception 'Active membership required'; end if;
if not exists(select 1 from inner_compass.people p where p.org_id=p_org and p.id=p_person) then raise exception 'Candidate not found in organisation'; end if;
if p_active then
if p_role='employee' and exists(select 1 from inner_compass.candidate_access c where c.org_id=p_org and c.user_id=p_user and c.access_role=p_role and c.person_id<>p_person) then raise exception 'Employee role already linked to another candidate'; end if;
insert into inner_compass.candidate_access(org_id,user_id,access_role,person_id) values(p_org,p_user,p_role,p_person) on conflict do nothing;
else delete from inner_compass.candidate_access where org_id=p_org and user_id=p_user and access_role=p_role and person_id=p_person; end if;
insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,case when p_active then 'candidate_access_granted' else 'candidate_access_revoked' end,jsonb_build_object('actor',auth.uid(),'user_id',p_user,'role',p_role,'person_id',p_person));
return true;
end $function$
;

