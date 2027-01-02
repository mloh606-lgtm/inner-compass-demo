-- R15.45: correct the obsolete display label without changing identity or assessment records.
-- Only Transport Group's synthetic practice records with this exact legacy department are in scope.
do $$
declare n integer; org uuid:='10000000-0000-4000-8000-000000000001'; org_name text;
begin
 select name into org_name from inner_compass.organisations where id=org;
 if org_name is distinct from 'Transport Group' then raise exception 'Organisation mismatch'; end if;
 if exists(select 1 from inner_compass.people where org_id=org and career->>'department'='Demo Academy' and career->>'synthetic' is distinct from 'true') then
  raise exception 'Unexpected non-practice record; review before updating';
 end if;
 update inner_compass.people
 set career=jsonb_set(career,'{department}',to_jsonb(org_name),false),revision=revision+1
 where org_id=org and career->>'department'='Demo Academy' and career->>'synthetic'='true';
 get diagnostics n=row_count;
 if n>0 then
  insert into inner_compass.audit_events(org_id,event_type,details)
  values(org,'r1545_department_label_correction',jsonb_build_object('previous_label','Demo Academy','configured_label',org_name,'records',n,'source','R15.45 maintenance'));
 end if;
end $$;
