-- 11J: restore demo-tenant eligibility by correcting only authenticated 11F fixture provenance.
-- Do not change authorised_memberships(), organisation memberships, or genuine personnel.
do $$
declare o uuid:='10000000-0000-4000-8000-000000000001'; missing integer; fixed integer;
begin
 if not exists(select 1 from inner_compass.organisations where id=o and name='Transport Group') then raise exception 'Demo organisation mismatch';end if;
 select count(*) into missing from inner_compass.people p where p.org_id=o and p.career->>'synthetic' is distinct from 'true';
 if missing=0 then return;end if;
 if missing<>15 then raise exception 'Unexpected unmarked demo population; stop';end if;
 update inner_compass.people p set career=jsonb_set(p.career,'{synthetic}','true'::jsonb,true),revision=p.revision+1
 where p.org_id=o and p.career->>'synthetic' is distinct from 'true'
 and p.employee_ref ~ '^DEMO-NADI-11-[123]-0[1-6]$' and p.display_name ~ '^Demo Candidate [ABC]0[1-6]$'
 and exists(select 1 from inner_compass.assessment_cohort_memberships m join inner_compass.audit_events a on a.org_id=m.org_id and a.event_type='assessment_cohort_demo_fixture' and a.details->>'cohort_id'=m.cohort_id::text and a.details->>'synthetic_only'='true' where m.org_id=p.org_id and m.person_id=p.id);
 get diagnostics fixed=row_count;
 if fixed<>15 or exists(select 1 from inner_compass.people p where p.org_id=o and p.career->>'synthetic' is distinct from 'true') then raise exception 'Fixture provenance or demo isolation check failed';end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(o,'assessment_fixture_synthetic_metadata_corrected',jsonb_build_object('source','11J corrective migration','count',fixed,'synthetic_only',true));
end $$;