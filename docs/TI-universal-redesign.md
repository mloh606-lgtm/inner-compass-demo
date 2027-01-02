# Talent Intelligence universal redesign
## Rendering and dependency audit
- workspace.html: Transport branch previously routes all reports to ICTalentManagement before the legacy renderIntelligence fallback; non-Transport renderUniversal also routes HR reports to ICTalentManagement. The legacy fallback uses synthetic portrait data and illustrative odds ratios, not authorised intelligence. Retire unreachable fallback; do not reintroduce its figures.
- Report exceptions: discovery -> ICPassport (ICDiscovery evidence workflow), organisation-chart -> ICOrgChart, operations -> ICActivityDesk, groups -> ICGroups. Preserve their routes, permissions, persistence and details.
- ICTalentManagement relies on ICWorkspace organisation context, ic_r03_management read, ic_r06_succession_read/review/nominate; settings evidence and competency management share the module. All scoring and evidence rules, RPC names, payloads, server policies and Talent Card remain unchanged.
- ic-one-shell injects an IDEAS guide into .r02 headings; workspace also injects a Discovery link. Avoid duplicate UI; preserve guide routes in the contextual guide and preserve direct Discovery link.
## Six domains
| Domain | Existing index/feature | Meaning |
| --- | --- | --- |
| Overview | 0 (investment overview, teams, person, outcomes, health) | Evidence-backed management brief |
| Discovery | 2 (coverage/dependency/movement/role); separate discovery queue | What is known, unknown and verified |
| Progression | 3 (needs/plans/effect), 4 (career progression) | Development and career review |
| Continuity | 5 (succession) | Approved coverage, nominations, position map |
| Contribution | 6 | Projects and assignments, measured outcomes |
| Signals | 1 (risk), 7 (research observations) | Documented risks and research, never a score |
Keep existing indices because rendered drill-downs depend on them. No financial or predictive inference from missing evidence. One global organisation selector. Compact A4 landscape first view, green/gold, meaningful registers and filters. Distinguish data unavailable from zero. 
## Acceptance
TI-03/04 domain navigation and overview; TI-05/06 discovery/progression and continuity; TI-07/08 contribution/signals and visual consolidation; TI-09 verify navigation, org isolation, existing read/write payloads and print; TI-10 release gate. Release only after approval; no production migration.
