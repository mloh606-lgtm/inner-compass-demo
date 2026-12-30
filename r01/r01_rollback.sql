-- Revert the R01 API and manifest projection only. Existing/new canonical business records remain intact.
-- Revert the R01 Git commit separately.
create or replace function public.ic_sandbox_snapshot()
returns jsonb language sql stable set search_path = '' as $$
select jsonb_build_object('people',coalesce(jsonb_agg(to_jsonb(s) order by s.employee_ref),'[]'::jsonb)) from (
select p.id,p.display_name as name,p.employee_ref,p.career,coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'product',pr.name,'status',a.status,'scores',r.native_scores,'dimensions',r.dimensions,'strengths',r.strengths,'development',r.development)) from inner_compass.assignments a join inner_compass.products pr on pr.id=a.product_id left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id where a.org_id=p.org_id and a.person_id=p.id and (r.assignment_id is null or r.source='Synthetic demonstration')),'[]'::jsonb) as assignments
from inner_compass.people p where p.org_id='10000000-0000-4000-8000-000000000001' and p.career->>'synthetic'='true') s;
$$;
drop function if exists public.ic_r01_bank(uuid,text,jsonb);
drop function if exists inner_compass.r01_bank(uuid,text,jsonb);
drop function if exists inner_compass.r01_receive_external(uuid,jsonb);
drop function if exists inner_compass.r01_assign_external(uuid,jsonb);
