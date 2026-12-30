-- Backwards-compatible snapshot extension: central catalogue and result provenance.
-- Existing synthetic-only filters, assignments, score payload and response shape retained.
create or replace function public.ic_sandbox_snapshot()
returns jsonb language sql stable set search_path = '' as $$
select jsonb_build_object(
 'products',(select jsonb_agg(jsonb_build_object('id',pr.id,'name',pr.name,'channel',pr.channel) order by pr.name) from inner_compass.products pr),
 'people',coalesce(jsonb_agg(to_jsonb(s) order by s.employee_ref),'[]'::jsonb))
from (
 select p.id,p.display_name as name,p.employee_ref,p.career,
 coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'product_id',pr.id,'product',pr.name,'status',a.status,'scores',r.native_scores,'dimensions',r.dimensions,'strengths',r.strengths,'development',r.development,'version',r.version,'source',r.source,'completed_at',r.completed_at))
 from inner_compass.assignments a join inner_compass.products pr on pr.id=a.product_id
 left join inner_compass.results r on r.org_id=a.org_id and r.assignment_id=a.id
 where a.org_id=p.org_id and a.person_id=p.id and (r.assignment_id is null or r.source='Synthetic demonstration')),'[]'::jsonb) as assignments
 from inner_compass.people p where p.org_id='10000000-0000-4000-8000-000000000001' and p.career->>'synthetic'='true'
) s;
$$;
