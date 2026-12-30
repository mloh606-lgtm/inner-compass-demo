-- R01: additive access layer over existing canonical Inner Compass tables.
-- No changes to existing tables, RLS, scoring engines, sandbox endpoints or records.
-- Real organisation access is limited to an active HR-admin membership, AAL2 and a live auth session.
create function inner_compass.r01_assign_external(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path = '' as $$
declare p_person uuid; p_id uuid; p_product text; p_campaign uuid; p_due date; a inner_compass.assignments%rowtype;
begin
  if jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Invalid assignment payload'; end if;
  p_person:=(p_payload->>'person_id')::uuid; p_id:=(p_payload->>'assignment_id')::uuid;
  p_product:=p_payload->>'product_id'; p_campaign:=nullif(p_payload->>'campaign_id','')::uuid; p_due:=nullif(p_payload->>'due_date','')::date;
  if p_id is null or p_person is null or p_product is null or p_product not in ('apx','born','leadersignature','pipo360') then raise exception 'Select an external instrument and candidate'; end if;
  -- Serialize retries and duplicate outstanding assignments per candidate.
  perform 1 from inner_compass.people where org_id=p_org and id=p_person and coalesce(career->>'synthetic','false') <> 'true' for update;
  if not found then raise exception 'Candidate not found in selected organisation'; end if;
  if p_campaign is not null and not exists(select 1 from inner_compass.campaigns where org_id=p_org and id=p_campaign) then raise exception 'Campaign not found in selected organisation'; end if;
  select * into a from inner_compass.assignments where org_id=p_org and id=p_id;
  if found then
    if row(a.person_id,a.product_id,a.campaign_id,a.due_date) is distinct from row(p_person,p_product,p_campaign,p_due) then raise exception 'Assignment identifier conflict'; end if;
    return jsonb_build_object('assignment_id',p_id,'duplicate',true);
  end if;
  if exists(select 1 from inner_compass.assignments where org_id=p_org and person_id=p_person and product_id=p_product and status in ('assigned','in_progress')) then raise exception 'An outstanding assignment already exists'; end if;
  insert into inner_compass.assignments(org_id,id,person_id,product_id,campaign_id,due_date,status) values(p_org,p_id,p_person,p_product,p_campaign,p_due,'assigned');
  insert into inner_compass.audit_events(org_id,event_type,assignment_id,details) values(p_org,'assessment_assigned',p_id,jsonb_build_object('product',p_product,'actor',auth.uid()));
  return jsonb_build_object('assignment_id',p_id,'duplicate',false);
end $$;
revoke all on function inner_compass.r01_assign_external(uuid,jsonb) from public,anon,authenticated;

create function inner_compass.r01_receive_external(p_org uuid,p_payload jsonb)
returns jsonb language plpgsql set search_path = '' as $$
declare x jsonb; rows jsonb; src text; a inner_compass.assignments%rowtype; response jsonb;
begin
  if jsonb_typeof(p_payload) is distinct from 'object' or p_payload->>'schema' is distinct from 'ic.assessment.exchange.v1' or p_payload->>'org_id' is distinct from p_org::text or octet_length(p_payload::text)>2000000 then raise exception 'Invalid result exchange envelope'; end if;
  src:=trim(p_payload->>'source'); rows:=p_payload->'records';
  if src is null or length(src) not between 1 and 200 or lower(src)='synthetic demonstration' or jsonb_typeof(rows) is distinct from 'array' then raise exception 'A real result source and records are required'; end if;
  if jsonb_array_length(rows) not between 1 and 1000 then raise exception 'Batch must contain 1 to 1000 records'; end if;
  if (select count(distinct v->>'assignment_id') from jsonb_array_elements(rows) v)<>jsonb_array_length(rows) then raise exception 'Missing or duplicate assignment identifiers'; end if;
  for x in select v from jsonb_array_elements(rows) v order by v->>'assignment_id' loop
    if jsonb_typeof(x) is distinct from 'object' or x->>'product_id' is null or x->>'product_id' not in ('apx','born','leadersignature','pipo360') then raise exception 'External instruments only; native VORSE must use its own engine'; end if;
    if jsonb_typeof(x->'native_scores') is distinct from 'object' or x->'native_scores'='{}'::jsonb or coalesce(x->'native_scores'->>'synthetic','false')='true' or coalesce(x->>'synthetic','false')='true' then raise exception 'Original non-synthetic native scores required'; end if;
    select aa.* into a from inner_compass.assignments aa join inner_compass.people p on p.org_id=aa.org_id and p.id=aa.person_id where aa.org_id=p_org and aa.id=(x->>'assignment_id')::uuid and coalesce(p.career->>'synthetic','false')<>'true';
    if not found or a.person_id::text is distinct from x->>'person_id' or a.product_id is distinct from x->>'product_id' then raise exception 'Assignment identity mismatch'; end if;
  end loop;
  -- Stable lock order; existing receiver performs immutable duplicate/conflict, type, date and status checks, atomic audit.
  select jsonb_agg(v order by v->>'assignment_id') into rows from jsonb_array_elements(rows) v;
  response:=inner_compass.receive_batch(p_org,src,rows);
  insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'assessment_batch_received',response||jsonb_build_object('actor',auth.uid(),'source',src));
  return response;
end $$;
revoke all on function inner_compass.r01_receive_external(uuid,jsonb) from public,anon,authenticated;

create function inner_compass.r01_bank(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare sandbox constant uuid:='10000000-0000-4000-8000-000000000001';
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2' or coalesce(auth.jwt()->>'is_anonymous','false')<>'false'
    or not exists(select 1 from auth.sessions s where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid() and (s.not_after is null or s.not_after>now())) then raise exception 'MFA-verified active session required' using errcode='42501'; end if;
  if p_action='organisations' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'name',o.name) order by o.name) from inner_compass.organisations o where o.id<>sandbox and exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=o.id and m.access_role='hr_admin')),'[]'::jsonb);
  end if;
  if p_org is null or p_org=sandbox or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then raise exception 'HR administrator access required for this organisation' using errcode='42501'; end if;
  if p_action='assign' then return inner_compass.r01_assign_external(p_org,p_payload); end if;
  if p_action='receive' then return inner_compass.r01_receive_external(p_org,p_payload); end if;
  if p_action<>'read' or p_action is null then raise exception 'Unknown assessment bank action'; end if;
  return jsonb_build_object(
    'schema','ic.assessment.bank.v1',
    'organisation',(select jsonb_build_object('id',o.id,'name',o.name) from inner_compass.organisations o where o.id=p_org),
    'products',(select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'channel',p.channel) order by p.name) from inner_compass.products p),
    'people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'employee_ref',p.employee_ref,'name',p.display_name) order by p.display_name) from inner_compass.people p where p.org_id=p_org and coalesce(p.career->>'synthetic','false')<>'true'),'[]'::jsonb),
    'campaigns',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name) order by c.name) from inner_compass.campaigns c where c.org_id=p_org),'[]'::jsonb),
    'assignments',coalesce((select jsonb_agg(jsonb_build_object('assignment_id',a.id,'person_id',a.person_id,'employee_ref',p.employee_ref,'name',p.display_name,'product_id',a.product_id,'campaign_id',a.campaign_id,'due_date',a.due_date,'status',a.status,'result',case when r.assignment_id is not null then jsonb_build_object('version',r.version,'source',r.source,'completed_at',r.completed_at,'native_scores',r.native_scores,'dimensions',r.dimensions,'strengths',r.strengths,'development',r.development,'received_at',r.received_at) else null end) order by p.display_name,a.product_id,a.id) from inner_compass.assignments a join inner_compass.people p on p.org_id=a.org_id and p.id=a.person_id left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id where a.org_id=p_org and coalesce(p.career->>'synthetic','false')<>'true'),'[]'::jsonb),
    'batches',coalesce((select jsonb_agg(to_jsonb(b) order by b.created_at desc) from (select id,source,created_at,record_count,accepted_count,duplicate_count from inner_compass.import_batches where org_id=p_org order by created_at desc limit 50)b),'[]'::jsonb)
  );
end $$;
revoke all on function inner_compass.r01_bank(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function inner_compass.r01_bank(uuid,text,jsonb) to authenticated;

create function public.ic_r01_bank(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path = '' as $$
 select inner_compass.r01_bank(p_org,p_action,p_payload);
$$;
revoke all on function public.ic_r01_bank(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.ic_r01_bank(uuid,text,jsonb) to authenticated;
grant usage on schema inner_compass to authenticated;
