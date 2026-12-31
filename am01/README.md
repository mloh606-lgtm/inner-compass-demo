# AM01 — Account lifecycle and administrator governance

## Scope
Settings → Account Management → organisation administration → Register / Manage access. Existing authentication, MFA, password and routing remain. Organisation system administrators may:
- Suspend another user's complete organisation access (reversible; role and candidate grants retained).
- Reactivate a suspended account (restore only its retained roles/grants).
- Remove a user from this organisation (revoke all roles, delete candidate-access grants, cancel pending/sent invitations; preserve historical candidates, assessments, memberships, audit records and the shared auth identity).
- Explicitly appoint a new role to a removed verified account, re-enrolling only that role; previous grants are not restored.
- Appoint/revoke system-admin role for another verified account, with other roles unaffected.

Self-suspension/removal and self-admin role changes are disabled. The last effective system administrator cannot be lost. System administration authority is local to the selected organisation; no global administrator or cross-application account deletion is introduced. New account invitations remain request-only; email delivery is not part of AM01.

## Enforcement
Private lifecycle table with RLS enabled, no direct client grants. Existing `authorised_memberships()` applies lifecycle, active membership, AAL2 and live auth-session checks, including for the existing HR and R01/R01X APIs. Requests started after suspension/removal are denied even with the same JWT. Previously displayed/downloaded data cannot be recalled. The shared Auth account/session is not deleted or changed. All account lifecycle changes require a recorded reason and audit event; administration mutations serialize per organisation and recheck actor authority.

## Tests
`am01_verification.sql` uses transaction-local synthetic accounts, sessions and claims; no real identity is impersonated, and fixtures are rolled back. Includes administrator appointment/revocation, self and last-admin protection, cross-organisation scope, unchanged JWT denial, candidate grant preservation, reactivation, removal, grant and invitation cancellation, shared login preservation, fresh appointment after removal, audit and cleanup. R01 and R01X regressions also pass. Baseline retained: two existing roles, one system administrator, 24 candidate demo records, 96 assignments and 59 results, zero lifecycle rows and zero test users. Signed-in browser acceptance still pending. Advisor's RLS-without-policy notice for the intentionally RPC-only lifecycle table is informational.

## Rollback
Revert the AM01 Git commit to restore prior UI while **retaining the server lifecycle enforcement**. Do not restore the old authorization function after suspensions: retained membership rows would become active inappropriately. If a full database rollback is ever necessary, first reconcile lifecycle states and access with explicit administrator approval; never drop the lifecycle table while it contains suspended/removed users. No existing business data was changed by this migration.
