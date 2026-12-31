# R09 — Talent campaigns, review cycles and decision governance

Release candidate based on R08.1 production. No new navigation section or roles: Campaigns uses the existing workspace shell and Assessment Bank. The former assessment campaign shortcut links to Campaigns. Four second-layer tabs: register, cohort, review, follow-up.

## Operational workflow
1. HR creates a cycle or configures an existing assessment campaign; defines dates, criteria and type. Promotion requires a registered role with competency requirements. Succession can select an active position.
2. HR adds people by team/search, links existing campaign assignments, and can allocate supported external assessments via the Assessment Bank's existing checks. Transport retains existing restrictions on external assignments.
3. HR opens the cycle, selects validated existing evidence and records panel calibration. Promotion requirements are snapshotted; a changed requirement requires recalibration. No native scores are altered.
4. HR records a human decision/recommendation, not an automated employment decision. Named follow-up owner, due date and completion outcome are recorded where applicable; one follow-up per member per review. A subsequent cycle can track subsequent action.
5. Close only after decisions and required follow-up are complete. Closed cycles cannot receive new assignments; existing result ingestion is unaffected.

No change to Candidate Talent Card, scoring, membership, assessment product adapters, personnel position or succession nomination. No automatic email, recurrence, promotion, nomination or R08 linkage introduced. Existing data is not seeded or rewritten.

## Release and acceptance
- Apply database/r09-campaign-reviews.sql via Supabase migration only with production approval. The migration is additive: private RLS-protected tables, HR/MFA gated RPC and closed-cycle assignment guard.
- tests/r09-verification.sql runs against isolated fixture IDs inside a transaction with ROLLBACK; never run fixture tests outside a rollback transaction. No real-user impersonation.
- tests/r09-campaigns.cjs checks navigation, UI contracts, SQL safeguards and pagination.
- Before promotion, verify main at the parent commit and save rollback ref; apply migration then fast-forward main to the release commit.
- Verify as an authorised HR user: register, cohort, review, follow-up, existing campaign, A4 landscape, mobile and print; cross-org and specialist roles remain denied. Visual acceptance remains pending; no browser preview of the candidate was available.
- If frontend rollback is required, restore parent application assets via a revert. Retain review records; do not drop tables or discard collected data. The additive migration does not require deleting existing data.
