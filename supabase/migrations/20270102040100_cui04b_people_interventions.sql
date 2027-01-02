-- CUI-04B: additive People-ID intervention foundation; legacy SOAP untouched.
create table inner_compass.coaching_interventions (
 org_id uuid not null,
 person_id uuid not null,
 id uuid not null default gen_random_uuid(),
 author_id uuid not null default auth.uid(),
 title text not null check (length(btrim(title)) between 1 and 200),
 created_at timestamptz not null default now(),
 primary key (org_id,id),
 foreign key (org_id,person_id) references inner_compass.people(org_id,id)
);
alter table inner_compass.coaching_interventions enable row level security;
revoke all on inner_compass.coaching_interventions from public,anon,authenticated;
create function public.ic_coaching_interventions(p_org uuid,p_person uuid,p_action text,p_title text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null or not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then
  raise exception 'Coaching access denied' using errcode='42501';
 end if;
 if p_action='read' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',id,'person_id',person_id,'title',title,'created_at',created_at) order by created_at desc,id) from inner_compass.coaching_interventions where org_id=p_org and person_id=p_person and author_id=auth.uid()),'[]'::jsonb);
 elsif p_action='create' then
  insert into inner_compass.coaching_interventions(org_id,person_id,author_id,title) values(p_org,p_person,auth.uid(),btrim(p_title)) returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'person_id',p_person);
 end if;
 raise exception 'Unsupported action' using errcode='22023';
end $$;
revoke all on function public.ic_coaching_interventions(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.ic_coaching_interventions(uuid,uuid,text,text) to authenticated;
