create function public.ic_r072_curriculum(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_version integer; v_status text; v_person uuid;
begin
if auth.uid() is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501'; end if;
if p_action='read' then return jsonb_build_object('pathways',coalesce((select jsonb_agg(to_jsonb(p)) from inner_compass.curriculum_pathways p where org_id=p_org),'[]'::jsonb),'requirements',coalesce((select jsonb_agg(to_jsonb(r)) from inner_compass.curriculum_requirements r where org_id=p_org),'[]'::jsonb),'assignments',coalesce((select jsonb_agg(to_jsonb(a)) from inner_compass.curriculum_assignments a where org_id=p_org),'[]'::jsonb)); end if;
if p_action='create' then insert into inner_compass.curriculum_pathways(org_id,version,name,population_rule) values(p_org,1,p_payload->>'name',coalesce(p_payload->'population_rule','{}'::jsonb)) returning id into v_id; return jsonb_build_object('id',v_id,'version',1); end if;
v_id=(p_payload->>'id')::uuid; v_version=(p_payload->>'version')::integer;
select status into v_status from inner_compass.curriculum_pathways where org_id=p_org and id=v_id and version=v_version for update;
if not found then raise exception 'Pathway not found'; end if;
case p_action
when 'requirement' then
if v_status<>'draft' then raise exception 'Only drafts can change'; end if;
insert into inner_compass.curriculum_requirements(org_id,pathway_id,version,gate,evidence_type,instrument_ref,curriculum_ref,mandatory,validity_days,validation_required) values(p_org,v_id,v_version,(p_payload->>'gate')::int,p_payload->>'evidence_type',p_payload->>'instrument_ref',p_payload->>'curriculum_ref',coalesce((p_payload->>'mandatory')::boolean,false),(p_payload->>'validity_days')::int,coalesce((p_payload->>'validation_required')::boolean,true));
when 'remove_requirement' then
if v_status<>'draft' then raise exception 'Only drafts can change'; end if;
delete from inner_compass.curriculum_requirements where org_id=p_org and pathway_id=v_id and version=v_version and id=(p_payload->>'requirement_id')::uuid;
when 'approve' then
if v_status<>'draft' or not exists(select 1 from inner_compass.curriculum_requirements where org_id=p_org and pathway_id=v_id and version=v_version and mandatory) then raise exception 'Draft with mandatory requirements required'; end if;
update inner_compass.curriculum_pathways set status='approved',approved_by=auth.uid(),approved_at=now() where org_id=p_org and id=v_id and version=v_version;
when 'renew' then
if v_status<>'approved' then raise exception 'Approved pathway required'; end if;
if exists(select 1 from inner_compass.curriculum_pathways where org_id=p_org and id=v_id and version>v_version) then raise exception 'Newer version exists'; end if;
insert into inner_compass.curriculum_pathways(org_id,id,version,name,population_rule) select org_id,id,version+1,name,population_rule from inner_compass.curriculum_pathways where org_id=p_org and id=v_id and version=v_version;
insert into inner_compass.curriculum_requirements(org_id,pathway_id,version,gate,evidence_type,instrument_ref,curriculum_ref,mandatory,validity_days,validation_required) select org_id,pathway_id,version+1,gate,evidence_type,instrument_ref,curriculum_ref,mandatory,validity_days,validation_required from inner_compass.curriculum_requirements where org_id=p_org and pathway_id=v_id and version=v_version;
when 'retire' then
if v_status<>'approved' then raise exception 'Approved pathway required'; end if;
update inner_compass.curriculum_pathways set status='retired' where org_id=p_org and id=v_id and version=v_version;
when 'assign' then
if v_status<>'approved' then raise exception 'Approved pathway required'; end if;
v_person=(p_payload->>'person_id')::uuid;
insert into inner_compass.curriculum_assignments(org_id,person_id,pathway_id,version,assigned_by) values(p_org,v_person,v_id,v_version,auth.uid()) on conflict do nothing;
else raise exception 'Unknown action';
end case;
return jsonb_build_object('ok',true);
end $$;
revoke all on function public.ic_r072_curriculum(uuid,text,jsonb) from public,anon;
grant execute on function public.ic_r072_curriculum(uuid,text,jsonb) to authenticated;
