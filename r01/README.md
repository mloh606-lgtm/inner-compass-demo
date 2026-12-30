# Inner Compass ONE R01 — unified assessment bank

## Scope and paths

- Existing main application: `workspace.html#assessments` (demo catalogue).
- Authenticated organisation bank: `workspace.html#assessments/organisation/catalogue`, with Assignments, Receiving Centre and Talent Hive exchange tabs. Authentication and MFA remain in the existing Account Management toolkit.
- Legacy browser-local records: Settings > Legacy browser-local assessment tools. Retained for export/reconciliation. No automatic transfer because their local identifiers and provenance cannot be assumed to match central assignments.
- Existing database tables remain authoritative: `inner_compass.products`, `people`, `assignments`, `results`, `campaigns`, `import_batches`, `audit_events`. No new table, no seed data.
- `public.ic_r01_bank` is a narrow invoker RPC. The private security-definer implementation requires a live AAL2 session, active HR-admin membership and organisation scope. No anonymous execution or direct table grants. The demo organisation is excluded from authenticated writes.
- External assignment and result ingestion: APX, B.O.R.N., LeaderSignature, PIPO360. Native VORSE result import is prohibited; native questionnaire, engine and sandbox coaching are unchanged. Authenticated VORSE delivery is a subsequent implementation.
- Provider-specific Excel/API adapters are not implemented; JSON receiving contract is established. PIPO360 has no baseline results. The real NexPipo Academy organisation has zero candidate records; no fabricated candidates or scores were introduced.

## Exchange interfaces

`ic.assignment.manifest.v1`: organisation ID and records with stable assignment, person, employee reference, instrument, campaign and due date identifiers.

`ic.assessment.exchange.v1`: envelope `schema`, `org_id`, `source`, `records`. Each record contains `assignment_id`, `person_id`, `product_id`, `version`, `completed_at` (ISO timestamp), `native_scores` (nonempty provider-specific object), optional `dimensions` (object), `strengths` and `development` (arrays). Source is shared across a batch; use distinct batches for distinct sources. Up to 1,000 rows and 2 MB; all-or-nothing. Identical completed results are idempotent and conflicting results are rejected. No cross-instrument normalisation.

`ic.talent.evidence.v1`: authorised manual JSON export of actual result evidence with canonical identifiers, provenance, original scores, dimensions, strengths and development. Not a live Talent Hive connection; identity mapping and authorisation must precede any cross-system import. Coaching, credentials and raw questionnaire answers are not exported.

## Verification

- Execute `r01_verification.sql` as a database owner (transaction fixtures rolled back; no real account impersonation).
- Run `node r01/r01_client_test.cjs` from repository root.
- Demo snapshot original field projection digest before/after: `1db9866fec9d2bf58e98f337cf9e6ef4`.
- Existing baseline: 2 organisations, 24 synthetic people, 96 assignments, 59 persisted results, 5 products. No test artifacts remain.
- Signed-in browser acceptance remains required: sign in with existing authorised HR admin, verify MFA, open organisation bank, check catalogue, empty candidate register, assignment/import denial where appropriate, and return routing. Browser binary unavailable during implementation.

## Rollback

Revert the R01 Git commit to restore R00 UI; apply `r01_rollback.sql` to remove new APIs and restore the previous demo projection if required. This is intentionally non-destructive: any legitimate result/assignment records created after rollout remain in the original canonical tables. Do not delete business data as a rollback mechanism.
