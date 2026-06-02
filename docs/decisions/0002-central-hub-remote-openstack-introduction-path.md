# Decision 0002: Central Hub Remote OpenStack Introduction Path

## Status
Accepted for Prototype (2026-05-22)

## Context
The Central Hub remote OpenStack prototype needs a no-floating-IP path from the
Hub or broker to a private K3s API and notebook service in user-owned
OpenStack projects.

Live smoke evidence exists for three paths:

- EdgeVPN private-only discovery starts on Kairos, but it does not connect
  across `CCR190024`, `TRA230023`, and the operator host without a reachable
  relay, bootstrap peer, public rendezvous path, or broker-controlled outbound
  tunnel.
- Iroh/pai-sho with public relays reached K3s and browser notebook traffic with
  no floating IPs.
- A broker-owned outbound tunnel has the best production control model, but no
  OpenStack smoke has validated it yet.

## Decision
Use Iroh/pai-sho as the next prototype introduction path.

This is not production approval.

Production approval requires:

- threat review for public relay trust, ticket handling, and replay risk;
- broker-owned ticket lifecycle and audit logging;
- replacement for smoke-only artifact helper ticket and kubeconfig collection;
- no user Pod access to OpenStack credentials, kubeconfigs, pai-sho tickets, or
  broker credentials;
- reconnect, latency, CPU, and cleanup repeatability evidence.

Stop the EdgeVPN private-only path until it has a reachable relay or bootstrap
design.

Keep the broker-owned outbound tunnel as the preferred production control
candidate if pai-sho cannot meet the security gates.

## Rationale
Iroh/pai-sho is the only tested path that currently satisfies the no-floating-IP
network requirement and reaches browser notebook behavior.

Evidence from commit `16ead0d38ad50b095b23f70e813c9555c4b68b30`:

- TRA-only K3s smoke passed through pai-sho with no floating IPs.
- CCR plus TRA K3s smoke passed through pai-sho with no floating IPs.
- Full TRA JupyterHub browser and kernel WebSocket smoke passed through
  pai-sho plus `kubectl port-forward`.
- Cleanup read-back after each run returned no matching servers, volumes,
  keypairs, or security groups.

EdgeVPN remains viable only with new relay/bootstrap work. The current
private-only path announces tenant addresses that are not routable between
projects or from the operator host.

Broker-owned outbound tunnels remain attractive because they keep relay,
identity, audit, and cleanup under the broker boundary. They need a separate
live spike before production selection.

## Implementation Notes
- The next broker prototype may use `pai-sho v0.2.2` for K3s API reachability.
- The broker prototype must not copy the smoke-only console-log ticket transfer
  into production code.
- The broker must own ticket creation, storage, rotation, revocation, and audit
  events.
- The remote notebook namespace must not receive OpenStack credentials,
  kubeconfigs, pai-sho tickets, broker tokens, or Outpost service keys.
- Production design must keep the project network private and must not require
  broad inbound security group rules or floating IPs.

## Consequences
- Broker prototype work can continue without waiting for EdgeVPN relay design.
- EdgeVPN work narrows to relay/bootstrap investigation instead of private-only
  discovery retries.
- Security review must treat pai-sho tickets as control-plane credentials.
- Artifact helper VMs remain smoke-only diagnostics and are not production
  architecture.
- Production can still choose broker-owned outbound tunnels if pai-sho fails
  threat review or repeatability tests.

## Related
- `docs/central-hub-remote-openstack-implementation-plan.md`
- `docs/remote-kairos-pai-sho-jupyterhub-smoke.md`
- `docs/remote-kairos-edgevpn-jupyterhub-smoke.md`
- `scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`
- `scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh`
- GitLab work item: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
