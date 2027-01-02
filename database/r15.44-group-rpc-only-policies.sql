-- Explicit direct-access deny policies supplement the existing table revocations and RPC-only access.
create policy talent_groups_rpc_only on inner_compass.talent_groups for all to anon,authenticated using (false) with check (false);
create policy talent_group_memberships_rpc_only on inner_compass.talent_group_memberships for all to anon,authenticated using (false) with check (false);
