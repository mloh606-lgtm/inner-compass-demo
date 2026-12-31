-- R07.2 staged private persistence; no client access until authorised API certification.
create table inner_compass.curriculum_pathways (
 org_id uuid not null references inner_compass.organisations(id),
 id uuid not null default gen_random_uuid(), version integer not null check(version>0),
 name text not null check(length(trim(name))>0), population_rule jsonb not null default '{}' check(jsonb_typeof(population_rule)='object'),
 status text not null default 'draft' check(status in ('draft','approved','retired')),
 approved_by uuid, approved_at timestamptz,
 primary key(org_id,id,version),
 check(status='draft' or (approved_by is not null and approved_at is not null))
);
create table inner_compass.curriculum_requirements (
 org_id uuid not null, pathway_id uuid not null, version integer not null, id uuid not null default gen_random_uuid(),
 gate integer not null check(gate between 1 and 5), evidence_type text not null check(evidence_type in ('identity','career','assessment','contribution','observation','management_review','learning')),
 instrument_ref text, curriculum_ref text, mandatory boolean not null default false, validity_days integer check(validity_days>0), validation_required boolean not null default true,
 primary key(org_id,pathway_id,version,id), foreign key(org_id,pathway_id,version) references inner_compass.curriculum_pathways(org_id,id,version)
);
create table inner_compass.curriculum_assignments (
 org_id uuid not null, person_id uuid not null, pathway_id uuid not null, version integer not null,
 assigned_by uuid not null, assigned_at timestamptz not null default now(),
 primary key(org_id,person_id,pathway_id,version),
 foreign key(org_id,person_id) references inner_compass.people(org_id,id),
 foreign key(org_id,pathway_id,version) references inner_compass.curriculum_pathways(org_id,id,version)
);
alter table inner_compass.curriculum_pathways enable row level security;
alter table inner_compass.curriculum_requirements enable row level security;
alter table inner_compass.curriculum_assignments enable row level security;
revoke all on inner_compass.curriculum_pathways,inner_compass.curriculum_requirements,inner_compass.curriculum_assignments from public,anon,authenticated;
