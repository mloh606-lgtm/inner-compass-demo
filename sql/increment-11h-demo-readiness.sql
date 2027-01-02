-- 11H: make the untouched demonstration intake available for the new setup path.
alter function inner_compass.cohort_setup(uuid,text,jsonb) set timezone to 'Asia/Kuala_Lumpur';
with ready as (
 update inner_compass.assessment_cohorts c set state='registered',revision=revision+1,updated_at=now()
 where c.org_id='10000000-0000-4000-8000-000000000001' and c.reference='AC-00000003'
 and c.name='Demo · NADI Graduate Intake C' and c.state='draft' and c.revision=1
 and exists(select 1 from inner_compass.audit_events a where a.org_id=c.org_id and a.event_type='assessment_cohort_demo_fixture' and a.details->>'cohort_id'=c.id::text)
 and (select count(*) from inner_compass.assessment_cohort_memberships m where m.org_id=c.org_id and m.cohort_id=c.id and m.ended_on is null)=3
 returning c.org_id,c.id,c.reference
)
insert into inner_compass.audit_events(org_id,event_type,details)
select org_id,'assessment_cohort_demo_ready',jsonb_build_object('source','11H fixture migration','cohort_id',id,'reference',reference,'synthetic_only',true) from ready;
