# R01X — Inner Compass Assessment Exchange Standard

## Purpose
Add a sixth or later external assessment without editing the UI, changing the result tables or adding a hard-coded instrument identifier. The existing five instruments remain shared catalogue entries. Registered instruments are organisation-private and use the canonical products table, with separate registry metadata. This is a generic JSON-compatible plug-in path, not an implementation of each provider's native API/Excel translation.

## Operations
Main application → Assessments → Organisation Bank:
1. Catalogue → Register assessment: name, stable code, provider delivery channel. Creates a draft scoped to that organisation. The system generates a tenant-namespaced product ID.
2. Standards & adapters → Test version: download the blank sample envelope, fill it using the provider's original output, upload and validate. Checks shape and one provider version. No sample data is retained as assessment results; the registry retains the version and validation time/count only. Repeat for every new version of a registered custom instrument.
3. Assignments: only ready JSON adapter instruments may receive external assignments. Download manifest from Receiving Centre and map provider identifiers to canonical assignment/person IDs.
4. Receiving Centre: upload real JSON. Client preflight plus transactional server dry-run checks the actual canonical receiver. No data is saved during dry-run; explicit confirmation invokes the same receiver again. Atomic commit, exact duplicate protection, source/version preservation.
5. Standards & adapters → Propose mapping: record an organisation/product/instrument-version/mapping-version pair with original dimension keys and canonical text labels. Immutable mapping proposals; no numeric conversion and no automatic application to scores.
6. Talent Hive exchange: original result evidence plus explicitly labelled mapping proposals. No direct Talent Hive connection or automatic identity reconciliation.

The machine-readable Draft 2020-12 JSON Schema is `assessment-exchange-v1.schema.json`; use the existing R01 manifest and exchange envelopes. Beyond syntax, the receiver enforces UUID identity, organisation scope, outstanding/completed status, date, duplicate/conflicting results, and custom provider version conformance. Test sample conformance is structural, not certification of provider methodology or authenticity. Existing shared external products remain compatible with R01 results and are not forced through custom version certification. Native VORSE remains engine-only.

## Security and data
The existing active HR-admin/MFA/live-session checks remain authoritative. Private registry tables are RLS-enabled, with zero anonymous/authenticated direct grants. The service-role projection can read profile metadata solely for sandbox catalogue filtering; organisation-private products never appear in the demo. Security Advisor's RLS-without-policy notices for these intentionally RPC-only tables are informational. No service credentials, test scores or actual provider secrets are stored in the registry.

## Test and rollback
- `node r01/r01_client_test.cjs` and `node r01x/r01x_client_test.cjs`
- Run R01 and R01X SQL verification as database owner. All fixtures are rolled back (no impersonation).
- Baseline remains 5 products, 5 profiles, 24 synthetic people, 96 assignments, 59 results, no custom validation/mapping test fixtures.
- Revert the R01X Git commit for UI rollback. `r01x_rollback.sql` disables R01X write actions and restores R01 behaviour while keeping tenant isolation and business records. It intentionally retains metadata tables to avoid data loss. Do not revert the demo privacy filter or delete registered products/results.
- Live signed-in browser acceptance remains outstanding; no extra provider-specific adapter deployment or production deployment was initiated.
