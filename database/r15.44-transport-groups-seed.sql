-- Populate only the isolated Transport Group practice organisation, from existing approved distinctions.
do $$
declare oid uuid:='10000000-0000-4000-8000-000000000001'; g record; gid uuid; pid uuid; d date:=(now() at time zone 'Asia/Kuala_Lumpur')::date; n int;
begin
 if not exists(select 1 from inner_compass.organisations where id=oid and name='Transport Group') or (select count(*) from inner_compass.people where org_id=oid)<>60 or exists(select 1 from inner_compass.people where org_id=oid and career->>'synthetic' is distinct from 'true') then raise exception 'Practice population isolation check failed';end if;
 for g in select * from (values('H','High Potential','Talent pool'),('S','Succession Pool','Succession'),('R','Ready Now','Career'),('M','Mentors','Development')) x(code,name,category) loop
  insert into inner_compass.talent_groups(org_id,name,category,description) values(oid,g.name,g.category,'Initial membership based on approved talent distinctions.') returning id into gid;
  insert into inner_compass.talent_group_memberships(org_id,group_id,person_id,from_date,admission_reason)
  select distinct oid,gid,t.person_id,d,'Initial admission based on approved '||g.name||' distinction.' from inner_compass.talent_distinctions t where t.org_id=oid and t.code=g.code and t.state='approved';
  get diagnostics n=row_count;
  if g.code='M' then
   select person_id into pid from inner_compass.talent_group_memberships where org_id=oid and group_id=gid order by person_id limit 1;
   if pid is not null then insert into inner_compass.talent_group_memberships(org_id,group_id,person_id,from_date,to_date,admission_reason,end_reason) values(oid,gid,pid,d-90,d-7,'Initial mentoring cycle.','Mentoring cycle completed.');end if;
  end if;
  insert into inner_compass.audit_events(org_id,event_type,details) values(oid,'r1544_group_initial_population',jsonb_build_object('source','Transport Group practice population','group_id',gid,'active_members',n));
 end loop;
end $$;
