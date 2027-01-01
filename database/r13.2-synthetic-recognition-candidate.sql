-- Isolated recognition fixtures. Reserved non-login actor identifiers, never real user IDs.
-- No change to production authorisation rules or RPC.
begin;
do $$
declare o uuid:='10000000-0000-4000-8000-000000000001'; n uuid:='ffffffff-ffff-4fff-8fff-000000000001'; d uuid:='ffffffff-ffff-4fff-8fff-000000000002';
begin
 if not exists(select 1 from inner_compass.organisations where id=o and name='Transport Group') or exists(select 1 from inner_compass.people where org_id=o and career->>'synthetic' is distinct from 'true') or exists(select 1 from auth.users where id in(n,d)) then raise exception 'Synthetic fixture guard failed'; end if;
 insert into inner_compass.talent_distinctions(org_id,person_id,code,reason,evidence_ref,target_role,nominated_by,nominated_at,state,decided_by,decided_at,review_date)
 select o,p.id,v.code,v.reason,'R13-FIXTURE:'||p.employee_ref||':'||v.code,case when v.code in('S','R') then 'Department Manager' end,n,timestamptz '2026-12-15 09:00+08',case when (p.seq+v.k)%4=0 then 'pending' else 'approved' end,case when (p.seq+v.k)%4<>0 then d end,case when (p.seq+v.k)%4<>0 then timestamptz '2026-12-20 09:00+08' end,date '2027-06-30'
 from (select *,row_number() over(order by employee_ref) seq from inner_compass.people where org_id=o and career->>'seed_batch'='r13-20270101') p cross join (values ('D','Sustained delivery of agreed commitments',1),('H','Potential for broader responsibilities',2),('S','Identified for succession consideration',3),('R','Readiness evidence for target role',4),('M','Contribution to colleague development',5),('C','Department improvement contribution',6)) v(code,reason,k)
 where (p.seq+v.k)%5=0 and not exists(select 1 from inner_compass.talent_distinctions x where x.org_id=o and x.evidence_ref='R13-FIXTURE:'||p.employee_ref||':'||v.code);
end $$;
commit;
