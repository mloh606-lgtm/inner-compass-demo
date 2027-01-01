-- R13.1 candidate API. Apply after recognition schema, only after security tests.
begin;
create function inner_compass.r13_distinctions(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); rec inner_compass.talent_distinctions%rowtype; v_id uuid; v_state text;
begin
 if u is null or not exists(select 1 from inner_compass.authorised_memberships() m where m.org_id=p_org and m.access_role='hr_admin') then
 raise exception 'Access denied' using errcode='42501'; end if;
 -- Reuse existing management gate, including synthetic organisation isolation.
 perform inner_compass.r03_management(p_org,'read','{}'::jsonb);
 if p_action='read' then
 return (select coalesce(jsonb_agg(to_jsonb(d) order by d.nominated_at desc),'[]'::jsonb) from inner_compass.talent_distinctions d where d.org_id=p_org);
 elsif p_action='nominate' then
 insert into inner_compass.talent_distinctions(org_id,person_id,code,reason,evidence_ref,target_role,nominated_by,review_date)
 values(p_org,(p_payload->>'person_id')::uuid,p_payload->>'code',trim(p_payload->>'reason'),trim(p_payload->>'evidence_ref'),nullif(trim(p_payload->>'target_role'),''),u,(p_payload->>'review_date')::date) returning * into rec;
 elsif p_action='decide' then
 v_id:=(p_payload->>'id')::uuid; v_state:=p_payload->>'state';
 if v_state is null or v_state not in ('approved','rejected') then raise exception 'Invalid decision'; end if;
 update inner_compass.talent_distinctions set state=v_state,decided_by=u,decided_at=now()
 where org_id=p_org and id=v_id and state='pending' and nominated_by<>u returning * into rec;
 if not found then raise exception 'Pending nomination unavailable or independent reviewer required';end if;
 elsif p_action='revoke' then
 v_id:=(p_payload->>'id')::uuid;
 if nullif(trim(p_payload->>'reason'),'') is null then raise exception 'Revocation reason required'; end if;
 update inner_compass.talent_distinctions set state='revoked',revoked_by=u,revoked_at=now(),revocation_reason=trim(p_payload->>'reason')
 where org_id=p_org and id=v_id and state='approved' returning * into rec;
 if not found then raise exception 'Approved distinction unavailable'; end if;
 else raise exception 'Unsupported action';end if;
 insert into inner_compass.audit_events(org_id,event_type,details) values(p_org,'r13_distinction_'||p_action,jsonb_build_object('actor',u,'id',rec.id,'state',rec.state));
 return to_jsonb(rec);
end $$;
revoke all on function inner_compass.r13_distinctions(uuid,text,jsonb) from public,anon;
grant execute on function inner_compass.r13_distinctions(uuid,text,jsonb) to authenticated;
create function public.ic_r13_distinctions(p_org uuid,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$ select inner_compass.r13_distinctions(p_org,p_action,p_payload) $$;
revoke all on function public.ic_r13_distinctions(uuid,text,jsonb) from public,anon;
grant execute on function public.ic_r13_distinctions(uuid,text,jsonb) to authenticated;
commit;
