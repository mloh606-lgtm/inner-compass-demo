create function inner_compass.r02_coverage(p_org uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare output jsonb;
begin
if not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then raise exception 'Access denied' using errcode='42501'; end if;
with latest as (
select distinct on (o.person_id,o.competency_id) o.person_id,o.competency_id,o.observed_level
from inner_compass.competency_observations o join inner_compass.competency_library c on c.org_id=o.org_id and c.id=o.competency_id and c.scale_version=o.scale_version
where o.org_id=p_org and o.validation_state='validated' and o.observed_at<=now()
order by o.person_id,o.competency_id,o.observed_at desc,o.id desc
), counts as (
select r.team_ref,r.competency_id,c.name,r.required_level,r.required_depth,r.critical,
count(p.id)::int as population,count(l.person_id)::int as evidenced,
count(l.person_id) filter(where l.observed_level>=r.required_level)::int as qualified
from inner_compass.competency_team_requirements r join inner_compass.competency_library c on c.org_id=r.org_id and c.id=r.competency_id
left join inner_compass.people p on p.org_id=r.org_id and p.career->>'department'=r.team_ref
left join latest l on l.person_id=p.id and l.competency_id=r.competency_id
where r.org_id=p_org and c.active
group by r.team_ref,r.competency_id,c.name,r.required_level,r.required_depth,r.critical
)
select coalesce(jsonb_agg(to_jsonb(counts)||jsonb_build_object('coverage_pct',case when evidenced=0 then null else least(100,round(100.0*qualified/required_depth,1)) end,'unverified_people',population-evidenced,'confirmed_shortfall',greatest(0,required_depth-qualified-(population-evidenced)),'observed_single_person_dependency',critical and qualified=1,'evidence_complete',population=evidenced) order by team_ref,name),'[]'::jsonb) into output from counts;
return output;
end $$;
revoke all on function inner_compass.r02_coverage(uuid) from public,anon,authenticated;
create function public.ic_r02_coverage(p_org uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select inner_compass.r02_coverage(p_org) $$;
revoke all on function public.ic_r02_coverage(uuid) from public,anon;
grant execute on function inner_compass.r02_coverage(uuid),public.ic_r02_coverage(uuid) to authenticated;