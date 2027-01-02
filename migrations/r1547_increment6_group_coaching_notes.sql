-- R15.47 increment 6: one private coaching note, permanently linked to group and person.
create table inner_compass.group_coaching_notes (
 org_id uuid not null, id uuid not null, group_id uuid not null, person_id uuid not null,
 author_id uuid not null, note text not null check (length(btrim(note)) between 1 and 10000),
 note_date date not null, group_name text not null, created_at timestamptz not null default now(),
 primary key(org_id,id),
 foreign key(org_id,group_id) references inner_compass.talent_groups(org_id,id),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id)
);
alter table inner_compass.group_coaching_notes enable row level security;
revoke all on inner_compass.group_coaching_notes from public,anon,authenticated;
create index group_coaching_notes_by_group on inner_compass.group_coaching_notes(org_id,author_id,group_id,note_date desc);
create index group_coaching_notes_by_person on inner_compass.group_coaching_notes(org_id,author_id,person_id,note_date desc);
create function inner_compass.group_coaching_notes_access(p_org uuid,p_action text,p_group uuid,p_person uuid,p_id uuid,p_note text,p_date date)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); g inner_compass.talent_groups%rowtype; existing inner_compass.group_coaching_notes%rowtype;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='coach') then
 raise exception 'Coaching access denied' using errcode='42501'; end if;
 if p_action='directory' then
 return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'name',t.name,'closed',t.closed_at is not null,'members',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name,'employee_ref',p.employee_ref) order by p.display_name,p.id) from inner_compass.people p where p.org_id=p_org and inner_compass.can_access_candidate(p_org,p.id,'coach') and exists(select 1 from inner_compass.talent_group_memberships m where m.org_id=p_org and m.group_id=t.id and m.person_id=p.id and m.to_date is null)),'[]'::jsonb)) order by t.closed_at nulls first,t.name,t.id) from inner_compass.talent_groups t where t.org_id=p_org and ((lower(t.category)='coaching' and exists(select 1 from inner_compass.talent_group_memberships m where m.org_id=p_org and m.group_id=t.id and m.to_date is null and inner_compass.can_access_candidate(p_org,m.person_id,'coach'))) or exists(select 1 from inner_compass.group_coaching_notes n where n.org_id=p_org and n.group_id=t.id and n.author_id=u and inner_compass.can_access_candidate(p_org,n.person_id,'coach')))),'[]'::jsonb);
 elsif p_action in ('group','person') then
 if p_action='person' and not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then raise exception 'Coaching access denied' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'person_id',n.person_id,'person_name',p.display_name,'group_id',n.group_id,'group_name',n.group_name,'date',n.note_date,'note',n.note,'created_at',n.created_at) order by n.note_date desc,n.created_at desc,n.id) from inner_compass.group_coaching_notes n join inner_compass.people p on p.org_id=n.org_id and p.id=n.person_id where n.org_id=p_org and n.author_id=u and inner_compass.can_access_candidate(p_org,n.person_id,'coach') and ((p_action='group' and n.group_id=p_group) or (p_action='person' and n.person_id=p_person))),'[]'::jsonb);
 elsif p_action='save' then
 if not coalesce(inner_compass.can_access_candidate(p_org,p_person,'coach'),false) then raise exception 'Coaching access denied' using errcode='42501';end if;
 if p_id is null or p_date is null or p_date>(now() at time zone 'Asia/Kuala_Lumpur')::date or coalesce(length(btrim(p_note)),0) not between 1 and 10000 then raise exception 'Enter a note and valid date' using errcode='22023';end if;
 select * into existing from inner_compass.group_coaching_notes where org_id=p_org and id=p_id;
 if found then
 if existing.author_id=u and existing.group_id=p_group and existing.person_id=p_person and existing.note=btrim(p_note) and existing.note_date=p_date then return jsonb_build_object('ok',true,'id',p_id);end if;
 raise exception 'Note conflict' using errcode='22023';end if;
 select * into g from inner_compass.talent_groups where org_id=p_org and id=p_group and lower(category)='coaching' and closed_at is null for share;
 if not found or not exists(select 1 from inner_compass.talent_group_memberships m where m.org_id=p_org and m.group_id=p_group and m.person_id=p_person and m.to_date is null) then raise exception 'Current coaching group membership required' using errcode='42501';end if;
 insert into inner_compass.group_coaching_notes(org_id,id,group_id,person_id,author_id,note,note_date,group_name) values(p_org,p_id,p_group,p_person,u,btrim(p_note),p_date,g.name) on conflict do nothing;
 if not exists(select 1 from inner_compass.group_coaching_notes n where n.org_id=p_org and n.id=p_id and n.author_id=u and n.group_id=p_group and n.person_id=p_person and n.note=btrim(p_note) and n.note_date=p_date) then raise exception 'Note conflict';end if;
 return jsonb_build_object('ok',true,'id',p_id);
 end if;
 raise exception 'Unsupported coaching note action' using errcode='22023';
end $$;
revoke all on function inner_compass.group_coaching_notes_access(uuid,text,uuid,uuid,uuid,text,date) from public,anon,authenticated;
grant execute on function inner_compass.group_coaching_notes_access(uuid,text,uuid,uuid,uuid,text,date) to authenticated;
create function public.ic_group_coaching_notes(p_org uuid,p_action text,p_group uuid default null,p_person uuid default null,p_id uuid default null,p_note text default null,p_date date default null)
returns jsonb language sql security invoker set search_path='' as $$select inner_compass.group_coaching_notes_access(p_org,p_action,p_group,p_person,p_id,p_note,p_date)$$;
revoke all on function public.ic_group_coaching_notes(uuid,text,uuid,uuid,uuid,text,date) from public,anon,authenticated;
grant execute on function public.ic_group_coaching_notes(uuid,text,uuid,uuid,uuid,text,date) to authenticated;
notify pgrst,'reload schema';