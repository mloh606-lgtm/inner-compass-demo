# R08 — Talent Investment & Outcomes Intelligence

Baseline: R07.7 main f97b5ba0b08ec1df3c8ea9acbd1747f349c745a2.

## User workflow
Talent Intelligence → Talent Health (existing tab) → Investment overview / Team comparison / Individual portfolio / Outcome evidence / Evidence health (original view). Existing team filter scopes the portfolio; individual and outcome views can select a named person. Existing tabs and evidence toolkit remain in place. Seven-row pagination keeps register views compact.

## Data contract and guardrails
- Existing HR-authorised ic_r03_management read and ic_r06_succession_read only; no database migration, new RPC, new role, seeds, writes, score conversion or new infrastructure.
- Validated current records only; omit pending, future and foreign candidate records. Distinct people and distinct person–competency gap closures; no double counting across repeated interventions. Current role targets, compatible before/after observations and R05 plan links are used without claiming causal effects.
- Contribution portfolio is separate from courses. Completed / closed is recorded workflow status, not proof of value. Paired baseline/latest measurements retain the original unit. Approved succession nominations only; critical-position coverage is based on the existing R06 succession register.
- Financial ROI is explicitly not measured: costs and independently attributable benefits are not present in the existing structured evidence contract. No inferred financial returns, talent ratings or risk predictions.
- Existing evidence health remains available. All original R04/R05 calculations, import/export v2 contracts, Candidate Talent Card markup, styles, print and assessment scoring remain unchanged.
- Scoped CSS follows the existing A4 landscape shell; mobile stacks panels and paginated tables. No customer-facing sample/demo labels added.

## Verification
54 R08/legacy assertions passed (including no evidence, incompatible and conflicting observations, revision/pending/future exclusion, role gap deduplication, scope, succession approval and HTML escaping). R04/R05 legacy fixture assertions passed with old revision-specific file assertions replaced by exact byte comparisons. Workspace differs solely in two asset-cache version strings. Existing R04, R05 and legacy analytics/transfer functions byte-identical.
Visual test harness included (requires Playwright plus a working Chromium installation); this environment's Chromium wrapper points at a missing binary. Comparative authenticated visual acceptance and A4 print verification remain outstanding. No deployment performed. 
