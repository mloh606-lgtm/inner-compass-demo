-- R14.9 UAT fixture enrichment only. Preserves native scores and UUIDs.
WITH eligible AS (
 select p.*,substring(p.employee_ref from '[0-9]+$')::int n,
 case p.career->>'department' when 'Human Resources' then 'People & Culture' when 'Finance' then 'Financial Services' when 'Engineering' then 'Engineering & Maintenance' when 'Customer Experience' then 'Customer Experience' when 'Corporate Services' then 'Corporate Services' else 'Service Operations' end family
 from inner_compass.people p join inner_compass.organisations o on o.id=p.org_id
 where o.name='Transport Group' and p.career->>'synthetic'='true' and p.career->'portrait_demo'->>'synthetic'='true' and p.employee_ref ~ '^(TG|DEMO)-[0-9]{3}$'
), prep as (
 select *, (career->'portrait_demo') d,
 jsonb_build_object(
 'responsibilities',case career->>'department' when 'Human Resources' then 'Coordinate workforce planning, employee support and talent reviews' when 'Finance' then 'Coordinate financial reporting, controls and budget reviews' when 'Engineering' then 'Coordinate technical service, reliability and maintenance improvements' when 'Customer Experience' then 'Coordinate customer service, feedback and service recovery' when 'Corporate Services' then 'Coordinate shared services, process governance and internal support' else 'Coordinate daily operations, safety and service delivery' end,
 'direct_reports',case when career->>'grade' like 'M%' then 'Functional team members' else 'No direct reports' end,
 'working_style',(array['Structured and collaborative','Independent with regular checkpoints','Practical and team-oriented','Analytical and discussion-led'])[1+n%4],
 'personality_evidence',(array['Practice observation: prefers structured discussions and preparation','Practice observation: seeks team input before decisions','Practice observation: focuses on practical delivery and feedback','Practice observation: explores alternatives before committing'])[1+n%4],
 'relationship_owner',coalesce(career->>'manager','HR Business Partner'),
 'last_promotion',coalesce(career->>'promotion',career->>'appointed')
 ) profile,
 jsonb_build_object('source','Synthetic HR record','job_family',family,'certification',case career->>'department' when 'Engineering' then 'Technical safety certification' when 'Operations' then 'Operational safety training' else 'Professional development programme' end,'qualification',(array['Bachelor’s degree','Professional diploma','Bachelor’s degree','Postgraduate certificate'])[1+n%4],'last_hr_review','2026-12-18','career_interest',(array['Cross-functional project leadership','Specialist career development','Team leadership','Broader functional responsibilities'])[1+n%4],'mobility_preference',(array['Current location preferred','Open to internal assignments','Flexible within Greater Kuala Lumpur'])[1+n%3]) hr
 from eligible
), updated as (
 update inner_compass.people p set employee_ref=regexp_replace(p.employee_ref,'^DEMO-','TG-'),
 career= (x.profile || p.career) || jsonb_build_object('portrait_demo',x.d ||
   case when x.d->'hr_profile' is null then jsonb_build_object('hr_profile',x.hr) else '{}'::jsonb end ||
   case when x.d->'competencies' is null then jsonb_build_object('competencies',jsonb_build_array(
    jsonb_build_object('name','Operational delivery','current',3+x.n%2,'target',4,'source','Synthetic manager observation'),
    jsonb_build_object('name','Stakeholder engagement','current',2+x.n%3,'target',4,'source','Synthetic project review'),
    jsonb_build_object('name','Planning & prioritisation','current',3+x.n%2,'target',4,'source','Synthetic manager observation'),
    jsonb_build_object('name','People development','current',2+x.n%2,'target',3,'source','Synthetic development review'))) else '{}'::jsonb end ||
   case when x.d->'interventions' is null then jsonb_build_object('interventions',jsonb_build_array(
     jsonb_build_object('type','Project / assignment','title',x.family||' improvement review','date','2026-10-20','status','Completed','note','Synthetic assignment evidence: documented process observations and recommendations'),
     jsonb_build_object('type','Training','title','Role effectiveness workshop','date','2026-11-15','status',case when x.n%3=0 then 'Completed' else 'In progress' end,'note','Synthetic learning record'),
     jsonb_build_object('type','Coaching','title','Career development discussion','date','2026-12-18','status','Completed','note','Synthetic coaching record'),
     jsonb_build_object('type','Project / assignment','title','Cross-functional planning assignment','date','2027-01-20','status',case when x.n%2=0 then 'In progress' else 'Planned' end,'note','Synthetic assignment record'))) else '{}'::jsonb end),
 revision=p.revision+1
 from prep x where p.org_id=x.org_id and p.id=x.id and p.revision=x.revision and (select count(*) from eligible)=60
 returning p.employee_ref
) select count(*) updated,count(*) filter(where employee_ref like 'TG-%') standard_ids from updated;
