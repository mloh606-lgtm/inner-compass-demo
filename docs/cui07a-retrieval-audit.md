# CUI-07A retrieval audit

Source audit at bb4e5b4. No runtime timings collected.
- Clients: professional snapshot RPC once per route entry; selected client triggers development register (organisation-wide author-scoped), intervention list, legacy history, and one session read per intervention (N+1). Target: scoped client snapshot with metadata and lazy private notes, reuse intervention metadata for development history.
- Development: professional snapshot and development register in parallel; target narrow authorised register with display names.
- My Coaching: universal self snapshot awaited before parallel intervention and appointment RPCs; snapshot not used by coaching branch. Move branch ahead of snapshot.
- Mutation: preserve server authorisation and refresh affected records only; export fresh authorised read intentionally retained.
- No cross-user persistent caching; invalidate on organisation/role/session change. Preserve legacy history and report scoring.
- Proposed request counts exclude auth bootstrap: selected client 3+N to 1 initial (lazy notes on demand); My Coaching 3 to 2; Development 2 to 1. Verify actual latency later; no claim of measured improvement.
