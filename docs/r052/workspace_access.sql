-- R05.2: apply after R05.1, only with production approval.
-- Existing session records and native scoring functions are not modified.
create function inner_compass.r052_workspace(p_org uuid,p_action text,p_assignment uuid,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare roles text[]; snapshot jsonb; transport constant uuid:='10000000-0000-4000-8000-000000000001'; session_hash text;
begin
 if p_action='organisations' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'roles',q.roles) order by q.name) from
   (select o.id,o.name,array_agg(distinct m.access_role order by m.access_role) roles from inner_compass.authorised_memberships() m join inner_compass.organisations o on o.id=m.org_id group by o.id,o.name) q),'[]'::jsonb);
 end if;
 select array_agg(access_role) into roles from inner_compass.authorised_memberships() where org_id=p_org;
 if roles is null then raise exception 'Organisation access denied' using errcode='42501'; end if;
 if p_action not in ('read','professional','self','submit','coach_save') then raise exception 'Unsupported action' using errcode='22023';end if;
 if octet_length(coalesce(p_payload,'{}')::text)>20000 then raise exception 'Payload too large'; end if;
 if p_org=transport and 'hr_admin'=any(roles) and p_action<>'self' then
  -- Native practice records are scoped to the authenticated account, not a shared browser token.
  session_hash:=encode(sha256(convert_to('ic-r052:'||auth.uid()::text||':'||p_org::text,'UTF8')),'hex');
  return public.ic_sandbox_poc(p_action,session_hash,p_assignment,coalesce(p_payload,'{}'::jsonb));
 end if;
 if p_action in ('submit','coach_save') then raise exception 'Native write not enabled for this organisation' using errcode='42501'; end if;
 if p_action='professional' and not (roles && array['hr_admin','assessor','coach']) then raise exception 'Professional access denied' using errcode='42501'; end if;
 -- Employee self-service exposes assignment status, not unreleased native results.
 select jsonb_build_object('products',coalesce((select jsonb_agg(jsonb_build_object('id',pr.id,'name',pr.name,'channel',pr.channel) order by pr.name) from inner_compass.products pr join inner_compass.assessment_exchange_profiles f on f.product_id=pr.id where f.owner_org_id is null),'[]'::jsonb),
 'people',coalesce(jsonb_agg(to_jsonb(s) order by s.employee_ref),'[]'::jsonb)) into snapshot
 from (select p.id,p.display_name as name,p.employee_ref,
 case when p_action='self' then '{}'::jsonb else coalesce(p.career,'{}'::jsonb) end career,
 coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'product_id',pr.id,'product',pr.name,'status',a.status,
 'scores',case when p_action<>'self' and inner_compass.can_access_candidate(p_org,p.id,'hr_admin') then r.native_scores end,
 'dimensions',case when p_action<>'self' and inner_compass.can_access_candidate(p_org,p.id,'hr_admin') then r.dimensions end,
 'version',case when p_action<>'self' and inner_compass.can_access_candidate(p_org,p.id,'hr_admin') then r.version end,
 'source',case when p_action<>'self' and inner_compass.can_access_candidate(p_org,p.id,'hr_admin') then r.source end,
 'completed_at',r.completed_at) order by a.id)
 from inner_compass.assignments a join inner_compass.products pr on pr.id=a.product_id
 left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id
 where a.org_id=p_org and a.person_id=p.id),'[]'::jsonb) assignments
 from inner_compass.people p where p.org_id=p_org and p.career->>'synthetic' is distinct from 'true' and
 (case when p_action='self' then inner_compass.can_access_candidate(p_org,p.id,'employee')
 else inner_compass.can_access_candidate(p_org,p.id,'hr_admin') or (p_action='professional' and (inner_compass.can_access_candidate(p_org,p.id,'assessor') or inner_compass.can_access_candidate(p_org,p.id,'coach'))) end)) s;
 return jsonb_build_object('snapshot',snapshot,'runs','[]'::jsonb,'coaching','[]'::jsonb,'seed','[]'::jsonb,'private_sessions','[]'::jsonb);
end $$;
revoke all on function inner_compass.r052_workspace(uuid,text,uuid,jsonb) from public,anon,authenticated;
create function public.ic_r052_workspace(p_org uuid,p_action text,p_assignment uuid default null,p_payload jsonb default '{}')
returns jsonb language sql security definer set search_path='' as $$
 select inner_compass.r052_workspace(p_org,p_action,p_assignment,p_payload)
$$;
revoke all on function public.ic_r052_workspace(uuid,text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.ic_r052_workspace(uuid,text,uuid,jsonb) to authenticated;
-- Retire anonymous legacy Edge access; retain native functions and all persisted rows.
revoke execute on function public.ic_sandbox_poc(text,text,uuid,jsonb) from service_role,anon,authenticated,public;
revoke execute on function public.ic_sandbox_snapshot() from service_role,anon,authenticated,public;
