-- Optional rollback for R15.30 synthetic pending source preparation only.
-- Never deletes evidence after an HR validation or rejection.
DO $rollback$
DECLARE
  org constant uuid := '10000000-0000-4000-8000-000000000001';
  path constant uuid := '75000000-0000-4000-8000-000000000001';
  system_actor constant uuid := '75000000-0000-4000-8000-000000003000';
  n integer;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('ic-r15.30-transport-seed'));
  IF (SELECT count(*) FROM inner_compass.people WHERE org_id=org) <> 60
    OR EXISTS (SELECT 1 FROM inner_compass.people WHERE org_id=org AND career->>'synthetic' IS DISTINCT FROM 'true')
    OR EXISTS (SELECT 1 FROM auth.users WHERE id=system_actor)
    THEN RAISE EXCEPTION 'Synthetic scope guard failed'; END IF;
  DELETE FROM inner_compass.passport_evidence e
  USING inner_compass.curriculum_requirements r
  WHERE (e.org_id,e.pathway_id,e.version,e.requirement_id)=(r.org_id,r.pathway_id,r.version,r.id)
    AND e.org_id=org AND e.pathway_id=path AND e.version=1
    AND e.submitted_by=system_actor AND e.validation_state='pending'
    AND e.source_kind='manual' AND e.source_ref LIKE 'R15.30 UAT / %'
    AND r.evidence_type IN ('identity','career')
    AND e.id=md5('r15.30:'||e.person_id||':'||r.id)::uuid;
  GET DIAGNOSTICS n=ROW_COUNT;
  IF n>0 THEN
    INSERT INTO inner_compass.audit_events(org_id,event_type,details)
    VALUES(org,'passport_uat_seed_rollback',jsonb_build_object('release','R15.30','system_provenance',system_actor,'actor_type','database_fixture','pending_records_removed',n));
  END IF;
END $rollback$;
