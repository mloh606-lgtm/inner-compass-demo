# CUI-08A release gates

Baseline d086e14; production rollback reference c504e1f. Catalog confirms intervention table and snapshot RPC absent, legacy session table present.

| ID | Priority | Dependency / defect | Acceptance |
|---|---|---|---|
| G01 | Blocker | Nine staged migrations | Apply in order with migration ledger, backup and rollback plan; no legacy data deletion |
| G02 | Blocker | Authenticated access and persistence unverified | Authorised create/read/update/SOAP/export, employee metadata only, cross-person/org denial, revision conflict; synthetic or approved test accounts only |
| G03 | Blocker | Original report renderer absent from native coaching | Preserve authorised existing report access and scoring; verify selected assignment and person; no silent functionality loss |
| G04 | Blocker | Transport compatibility unverified | Validate existing demo client IDs and legacy history; retain original pathway until parity verified |
| G05 | Blocker | Runtime navigation and data integrity | Verify native routes, rapid selection, organisation changes, no stale notes, Talent Card unchanged |
| G06 | Blocker | Unsaved SOAP drafts can be discarded on selection or intervention refresh | Guard navigation or preserve draft securely in memory; no persistent cross-user cache |
| G07 | Follow-up unless existing functionality lost | General Development portfolio and Self-Service published-form front door | Preserve existing routes; reconcile missing functionality before declaring universal integration complete |
| G08 | Acceptance | Actual latency and responsive layout | User-led desktop/mobile acceptance; no browser without approval |

Release sequence: 08B authenticated regression and remediation, 08C migration safeguards, 08D consolidated candidate and parity checks, 08E approved deployment, 08F live acceptance, 08G closeout. No deployment until blockers cleared or explicitly accepted by owner. No destructive rollback after new records exist; prefer application rollback with additive schema retained. No production changes in 08A.
