-- R15.30: isolated Transport Group UAT evidence preparation.
-- Non-login system provenance UUID; no human impersonation, no validated evidence.
-- Every review must still pass the existing authenticated HR RPC.
DO $seed$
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
     OR (SELECT count(*) FROM inner_compass.curriculum_assignments WHERE org_id=org AND pathway_id=path AND version=1) <> 60
     OR NOT EXISTS (SELECT 1 FROM inner_compass.curriculum_pathways WHERE org_id=org AND id=path AND version=1 AND status='approved')
     THEN RAISE EXCEPTION 'R15.30 synthetic scope guard failed'; END IF;
  INSERT INTO inner_compass.passport_evidence(org_id,id,person_id,pathway_id,version,requirement_id,source_kind,source_ref,observed_at,note,submitted_by)
  SELECT org,md5('r15.30:'||p.id||':'||r.id)::uuid,p.id,path,1,r.id,'manual',
    'R15.30 UAT / '||r.evidence_type||' / '||p.employee_ref, now(),
    CASE r.evidence_type WHEN 'identity' THEN 'Synthetic profile identity: employee reference and display name exist. Review the Identity tab before validating.'
      ELSE 'Synthetic career profile: department, position, joining and appointment details exist. Review the Career tab before validating.' END,
    system_actor
  FROM inner_compass.people p
  JOIN inner_compass.curriculum_assignments a ON (a.org_id,a.person_id)=(p.org_id,p.id) AND a.pathway_id=path AND a.version=1
  JOIN inner_compass.curriculum_requirements r ON (r.org_id,r.pathway_id,r.version)=(a.org_id,a.pathway_id,a.version)
  WHERE p.org_id=org AND r.evidence_type IN ('identity','career')
    AND nullif(trim(p.employee_ref),'') IS NOT NULL AND nullif(trim(p.display_name),'') IS NOT NULL
    AND (r.evidence_type='identity' OR (nullif(p.career->>'department','') IS NOT NULL AND nullif(p.career->>'position','') IS NOT NULL AND nullif(p.career->>'joined','') IS NOT NULL AND nullif(p.career->>'appointed','') IS NOT NULL))
    AND NOT EXISTS (SELECT 1 FROM inner_compass.passport_evidence e WHERE (e.org_id,e.person_id,e.pathway_id,e.version,e.requirement_id)=(p.org_id,p.id,path,1,r.id))
  ON CONFLICT (org_id,id) DO NOTHING;
  GET DIAGNOSTICS n=ROW_COUNT;
  IF n>0 THEN
    INSERT INTO inner_compass.audit_events(org_id,event_type,details)
    VALUES(org,'passport_uat_seed',jsonb_build_object('release','R15.30','system_provenance',system_actor,'actor_type','database_fixture','records',n,'validation_state','pending','synthetic_only',true));
  END IF;
END $seed$;
