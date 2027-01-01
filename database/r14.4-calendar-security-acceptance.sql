-- Run after candidate migration in an authorised test database. No employee writes.
do $$
begin
 if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='inner_compass' and c.relname='calendar_events' and c.relrowsecurity) then raise exception 'Calendar RLS absent';end if;
 if has_table_privilege('anon','inner_compass.calendar_events','SELECT,INSERT,UPDATE,DELETE') or has_table_privilege('authenticated','inner_compass.calendar_events','SELECT,INSERT,UPDATE,DELETE') then raise exception 'Direct calendar access exposed';end if;
 if has_function_privilege('anon','public.ic_r14_calendar(uuid,text,jsonb)','EXECUTE') or has_function_privilege('anon','inner_compass.r14_calendar(uuid,text,jsonb)','EXECUTE') then raise exception 'Anonymous RPC access exposed';end if;
 if not has_function_privilege('authenticated','public.ic_r14_calendar(uuid,text,jsonb)','EXECUTE') then raise exception 'Authenticated wrapper missing';end if;
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='ic_r14_calendar' and p.prosecdef) then raise exception 'Public wrapper is security definer';end if;
 if auth.uid() is null then
  begin
   perform public.ic_r14_calendar('00000000-0000-4000-8000-000000000000'::uuid,'read','{}'::jsonb);
   raise exception 'Unauthenticated calendar call unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
 end if;
end $$;
-- Authenticated acceptance additionally requires two real authorised test organisations:
-- HR can create, read, edit, cancel and (after end) complete within its organisation.
-- Member of A cannot read/change B; A cannot link B's person or campaign.
-- Stale revisions are rejected; exact create retry is idempotent; terminal rows immutable.
-- Audit events created once per successful change; no scores, campaign state or IDEAS update.
