-- R13.1 candidate migration; review and test before application.
begin;
create table inner_compass.talent_distinctions (
 org_id uuid not null references inner_compass.organisations(id),
 id uuid not null default gen_random_uuid(),
 person_id uuid not null,
 code text not null check(code in ('D','H','S','R','M','C')),
 reason text not null check(length(trim(reason))>0),
 evidence_ref text not null check(length(trim(evidence_ref))>0),
 target_role text,
 nominated_by uuid not null,
 nominated_at timestamptz not null default now(),
 state text not null default 'pending' check(state in ('pending','approved','rejected','revoked')),
 decided_by uuid,
 decided_at timestamptz,
 review_date date,
 revoked_by uuid,
 revoked_at timestamptz,
 revocation_reason text,
 check((state='revoked' and revoked_by is not null and revoked_at is not null and nullif(trim(revocation_reason),'') is not null) or (state<>'revoked' and revoked_by is null and revoked_at is null and revocation_reason is null)),
 primary key(org_id,id),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id),
 check(code not in ('S','R') or nullif(trim(target_role),'') is not null),
 check((state='pending' and decided_by is null and decided_at is null) or (state<>'pending' and decided_by is not null and decided_at is not null)),
 check(decided_by is null or decided_by<>nominated_by)
);
alter table inner_compass.talent_distinctions enable row level security;
revoke all on inner_compass.talent_distinctions from public,anon,authenticated;
create index talent_distinctions_person on inner_compass.talent_distinctions(org_id,person_id,state);
-- Access only through separately reviewed organisation-scoped RPC.
commit;
