-- Run as database owner. All temporary business rows are rolled back by the nested subtransaction.
-- No real account identity is used or simulated.
do $$
declare o uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); a uuid; v uuid; k text; z jsonb; rec jsonb; envelope jsonb; result jsonb; old_count int;
begin
  if has_function_privilege('anon','public.ic_r01_bank(uuid,text,jsonb)','execute') or not has_function_privilege('authenticated','public.ic_r01_bank(uuid,text,jsonb)','execute') or has_function_privilege('authenticated','inner_compass.r01_receive_external(uuid,jsonb)','execute') or has_function_privilege('authenticated','inner_compass.r01_assign_external(uuid,jsonb)','execute') then raise exception 'Unexpected grants'; end if;
  begin perform inner_compass.r01_bank(null,'organisations','{}'); raise exception 'Unauthenticated call accepted'; exception when insufficient_privilege then null; end;
  begin
    insert into inner_compass.organisations(id,name) values(o,'R01 transaction test');
    insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(o,p,'R01-TEST','R01 transaction test','{}');
    foreach k in array array['apx','born','leadersignature','pipo360'] loop
      a:=gen_random_uuid(); z:=jsonb_build_object('assignment_id',a,'person_id',p,'product_id',k);
      result:=inner_compass.r01_assign_external(o,z); if (result->>'duplicate')::boolean then raise exception 'New assignment incorrectly duplicate'; end if;
      result:=inner_compass.r01_assign_external(o,z); if not (result->>'duplicate')::boolean then raise exception 'Assignment retry not idempotent'; end if;
      begin perform inner_compass.r01_assign_external(o,z||jsonb_build_object('assignment_id',gen_random_uuid())); raise exception 'UNEXPECTED_DUPLICATE'; exception when others then if sqlerrm<>'An outstanding assignment already exists' then raise; end if; end;
      rec:=jsonb_build_object('assignment_id',a,'person_id',p,'product_id',k,'version','TEST-v1','completed_at','2025-01-01T00:00:00Z','native_scores',jsonb_build_object('native',42,'scale','provider-specific'),'dimensions','{}'::jsonb,'strengths','[]'::jsonb,'development','[]'::jsonb);
      envelope:=jsonb_build_object('schema','ic.assessment.exchange.v1','org_id',o,'source','R01 transaction test','records',jsonb_build_array(rec));
      result:=inner_compass.r01_receive_external(o,envelope);if result->>'accepted'<>'1' then raise exception 'Receive failed for %',k;end if;
      if not exists(select 1 from inner_compass.results where org_id=o and assignment_id=a and native_scores=rec->'native_scores' and version='TEST-v1') then raise exception 'Native data changed'; end if;
      result:=inner_compass.r01_receive_external(o,envelope);if result->>'duplicates'<>'1' then raise exception 'Exact duplicate failed';end if;
      begin perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('records',jsonb_build_array(rec||jsonb_build_object('native_scores','{"native":43}'::jsonb)))); raise exception 'UNEXPECTED_CONFLICT'; exception when others then if sqlerrm<>'Conflicting completed result' then raise; end if; end;
      begin perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('records',jsonb_build_array(rec||jsonb_build_object('person_id',gen_random_uuid())))); raise exception 'UNEXPECTED_IDENTITY'; exception when others then if sqlerrm<>'Assignment identity mismatch' then raise; end if; end;
    end loop;
    begin perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('org_id',gen_random_uuid())); raise exception 'UNEXPECTED_SCOPE'; exception when others then if sqlerrm<>'Invalid result exchange envelope' then raise; end if; end;
    begin perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('records',jsonb_build_array(rec||jsonb_build_object('product_id','vorse')))); raise exception 'UNEXPECTED_VORSE'; exception when others then if sqlerrm<>'External instruments only; native VORSE must use its own engine' then raise; end if; end;
    begin perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('records',jsonb_build_array(rec,rec))); raise exception 'UNEXPECTED_REPEAT'; exception when others then if sqlerrm<>'Missing or duplicate assignment identifiers' then raise; end if; end;
    begin perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('source','Synthetic demonstration')); raise exception 'UNEXPECTED_SYNTHETIC'; exception when others then if sqlerrm<>'A real result source and records are required' then raise; end if; end;
    -- Repeat assessment is allowed after a completed result. Verify an invalid second row rolls back the first.
    a:=gen_random_uuid(); v:=gen_random_uuid();
    perform inner_compass.r01_assign_external(o,jsonb_build_object('assignment_id',a,'person_id',p,'product_id','apx'));
    perform inner_compass.r01_assign_external(o,jsonb_build_object('assignment_id',v,'person_id',p,'product_id','born'));
    select count(*) into old_count from inner_compass.results where org_id=o;
    begin
      perform inner_compass.r01_receive_external(o,envelope||jsonb_build_object('records',jsonb_build_array(rec||jsonb_build_object('assignment_id',a,'product_id','apx'),rec||jsonb_build_object('assignment_id',v,'product_id','born','version',''))));
      raise exception 'UNEXPECTED_PARTIAL';
    exception when others then if sqlerrm<>'Invalid result payload' then raise; end if;
    end;
    if (select count(*) from inner_compass.results where org_id=o)<>old_count then raise exception 'Partial result committed'; end if;
    if exists(select 1 from inner_compass.assignments where org_id=o and id in (a,v) and status<>'assigned') then raise exception 'Partial assignment state committed'; end if;
    raise exception using errcode='Z0101',message='Rollback R01 test fixtures';
  exception when sqlstate 'Z0101' then null;
  end;
  if exists(select 1 from inner_compass.organisations where id=o) then raise exception 'Test fixture persisted';end if;
end $$;
select 'PASS: grants, no-session denial, 4 external instruments, assignment retry, outstanding duplicate, native score preservation, result retry, conflict, identity, organisation scope, VORSE, source, repeated IDs, atomic rollback and fixture cleanup' as verification;
