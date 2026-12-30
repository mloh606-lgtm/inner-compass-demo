-- Owner-only tests; every test row is removed by the enclosing subtransaction.
do $$
declare org_a uuid:=gen_random_uuid(); org_b uuid:=gen_random_uuid(); person uuid:=gen_random_uuid(); aid uuid:=gen_random_uuid(); pid text; payload jsonb; sample jsonb; envelope jsonb; response jsonb; r jsonb; old_a int;
begin
 if has_function_privilege('anon','public.ic_r01_bank(uuid,text,jsonb)','execute') or has_function_privilege('authenticated','inner_compass.r01x_register(uuid,jsonb)','execute') or has_function_privilege('authenticated','inner_compass.r01x_certify(uuid,jsonb)','execute') or has_table_privilege('authenticated','inner_compass.assessment_exchange_profiles','select') or has_table_privilege('authenticated','inner_compass.assessment_dimension_mappings','select') or has_table_privilege('authenticated','inner_compass.assessment_adapter_versions','select') then raise exception 'Unexpected public grant';end if;
 begin perform inner_compass.r01_bank(org_a,'register','{}');raise exception 'Unexpected unauthenticated access';exception when insufficient_privilege then null;end;
 begin
  insert into inner_compass.organisations(id,name) values(org_a,'R01X transaction A'),(org_b,'R01X transaction B');
  insert into inner_compass.people(org_id,id,employee_ref,display_name,career) values(org_a,person,'R01X-TEST','R01X test','{}'),(org_b,person,'R01X-TEST','R01X test','{}');
  payload:=jsonb_build_object('slug','sixth','name','Sixth test instrument','channel','api');
  response:=inner_compass.r01x_register(org_a,payload);pid:=response->>'product_id';
  if inner_compass.r01x_external_ready(org_a,pid) then raise exception 'Draft assigned prematurely';end if;
  if (inner_compass.r01x_register(org_a,payload)->>'duplicate')::boolean is not true then raise exception 'Registration retry failed';end if;
  if (inner_compass.r01x_register(org_b,payload)->>'product_id')=pid then raise exception 'Organisations share custom ID';end if;
  if exists(select 1 from jsonb_array_elements(public.ic_sandbox_snapshot()->'products') v where v->>'id'=pid) then raise exception 'Private product leaked to demo';end if;
  begin perform inner_compass.r01_assign_external(org_a,jsonb_build_object('assignment_id',aid,'person_id',person,'product_id',pid));raise exception 'UNEXPECTED_DRAFT';exception when others then if sqlerrm<>'Select an external instrument and candidate' then raise;end if;end;
  r:=jsonb_build_object('assignment_id',aid,'person_id',person,'product_id',pid,'version','provider-v1','completed_at','2025-01-01T00:00:00Z','native_scores','{"original":42,"scale":"native"}'::jsonb,'dimensions','{"axis":1}'::jsonb,'strengths','[]'::jsonb,'development','[]'::jsonb);
  sample:=jsonb_build_object('schema','ic.assessment.exchange.v1','org_id',org_a,'source','R01X test','records',jsonb_build_array(r));
  begin perform inner_compass.r01x_certify(org_a,jsonb_build_object('product_id',pid,'sample',sample||jsonb_build_object('records',jsonb_build_array(r||jsonb_build_object('native_scores','{}'::jsonb)))));raise exception 'UNEXPECTED_SAMPLE';exception when others then if sqlerrm<>'Invalid conformance record' then raise;end if;end;
  if inner_compass.r01x_external_ready(org_a,pid) then raise exception 'Rejected sample enabled instrument';end if;
  response:=inner_compass.r01x_certify(org_a,jsonb_build_object('product_id',pid,'sample',sample));
  if response->>'validated'<>'1' or not inner_compass.r01x_external_ready(org_a,pid) or inner_compass.r01x_external_ready(org_b,pid) then raise exception 'Readiness or tenant isolation failed';end if;
  if exists(select 1 from inner_compass.results where org_id=org_a) then raise exception 'Conformance sample persisted as result';end if;
  begin perform inner_compass.r01x_certify(org_b,jsonb_build_object('product_id',pid,'sample',sample));raise exception 'UNEXPECTED_SCOPE';exception when others then if sqlerrm<>'Only your registered external instrument can be enabled' then raise;end if;end;
  perform inner_compass.r01_assign_external(org_a,jsonb_build_object('assignment_id',aid,'person_id',person,'product_id',pid));
  begin perform inner_compass.r01_assign_external(org_b,jsonb_build_object('assignment_id',aid,'person_id',person,'product_id',pid));raise exception 'UNEXPECTED_SCOPE';exception when others then if sqlerrm<>'Select an external instrument and candidate' then raise;end if;end;
  begin perform inner_compass.r01_receive_external(org_a,sample||jsonb_build_object('records',jsonb_build_array(r||jsonb_build_object('version','provider-v2'))));raise exception 'UNEXPECTED_VERSION';exception when others then if sqlerrm<>'Instrument version has not passed conformance' then raise;end if;end;
  select count(*) into old_a from inner_compass.audit_events where org_id=org_a;
  response:=inner_compass.r01x_validate_batch(org_a,sample);
  if response->>'accepted'<>'1' or response->>'dry_run'<>'true' or response?'batch_id' then raise exception 'Dry run response invalid: %',response;end if;
  if exists(select 1 from inner_compass.results where org_id=org_a) or exists(select 1 from inner_compass.import_batches where org_id=org_a) or exists(select 1 from inner_compass.assignments where org_id=org_a and status<>'assigned') or (select count(*) from inner_compass.audit_events where org_id=org_a)<>old_a then raise exception 'Dry run persisted changes';end if;
  response:=inner_compass.r01_receive_external(org_a,sample);
  if response->>'accepted'<>'1' or not exists(select 1 from inner_compass.results where org_id=org_a and assignment_id=aid and native_scores=r->'native_scores') then raise exception 'Dynamic product result or score mismatch';end if;
  payload:=jsonb_build_object('product_id',pid,'assessment_version','provider-v1','mapping_version','map-v1','dimension_map','{"axis":"Canonical competency"}'::jsonb);
  perform inner_compass.r01x_mapping(org_a,payload);
  if (inner_compass.r01x_mapping(org_a,payload)->>'duplicate')::boolean is not true then raise exception 'Mapping retry failed';end if;
  begin perform inner_compass.r01x_mapping(org_a,payload||jsonb_build_object('dimension_map','{"axis":"Different"}'::jsonb));raise exception 'UNEXPECTED_MAPPING_CHANGE';exception when others then if sqlerrm<>'Mapping version already exists with different content' then raise;end if;end;
  begin perform inner_compass.r01x_mapping(org_b,payload);raise exception 'UNEXPECTED_MAPPING_SCOPE';exception when others then if sqlerrm<>'Instrument outside organisation catalogue' then raise;end if;end;
  begin perform inner_compass.r01x_mapping(org_a,payload||jsonb_build_object('mapping_version','map-v2','dimension_map','{"axis":0.5}'::jsonb));raise exception 'UNEXPECTED_NUMERIC';exception when others then if sqlerrm<>'Dimension map must contain source keys and canonical text labels only' then raise;end if;end;
  if not exists(select 1 from inner_compass.results where org_id=org_a and assignment_id=aid and native_scores=r->'native_scores' and dimensions=r->'dimensions') then raise exception 'Map affected score data';end if;
  raise exception using errcode='Z01X2',message='Rollback fixtures';
 exception when sqlstate 'Z01X2' then null;
 end;
 if exists(select 1 from inner_compass.organisations where id in(org_a,org_b)) or exists(select 1 from inner_compass.products where id=pid) then raise exception 'Fixture persisted';end if;
end $$;
select 'PASS: dynamic sixth instrument registration, idempotency, draft gate, sample validation, version gate, organisation scope, demo privacy, dry-run rollback, native score preservation, immutable label mappings, grants and cleanup' as verification;
