# Decision 0004: Next Remote OpenStack Control Path

## Status
Accepted for Prototype (2026-05-22)

## Context
Two prototype paths now have live evidence.

The central broker plus Iroh/pai-sho path reached the most complete notebook
behavior. It bootstrapped private Kairos/K3s infrastructure, reached K3s through
Iroh/pai-sho with no floating IPs, deployed JupyterHub, spawned a notebook Pod,
opened a browser path, opened a kernel WebSocket, executed code, and cleaned
resources.

The brokerless user-side agent path reached the first credential-boundary
proof. It denied unsigned, tampered, expired, replayed, project-mismatched, and
`no_floating_ip=false` desired state. It used signed desired state to create one
private Ubuntu Minimal VM in `TRA230023`, verified ownership tags, attached no
floating IP, deleted the server and port, and verified cleanup.

The paths answer different questions:

- central broker plus pai-sho answers notebook traffic and Hub UX questions;
- brokerless user-side agent answers credential ownership and distributed
  control questions.

## Decision
Build the next prototype slice on the brokerless user-side agent path.

The next slice is a local daemon skeleton with contract tests. It must not run
live OpenStack. It must not add K3s, Kairos, JupyterHub, Outpost, Iroh, pai-sho,
or Freenet.

The daemon skeleton must:

- listen only on `127.0.0.1`;
- accept signed desired-state envelopes;
- validate signature, expiry, replay, project, backend, action, TTL, and
  no-floating-IP policy;
- persist desired and observed state to a local state file;
- expose redacted status and audit events;
- run cleanup reconciliation against a fake OpenStack adapter;
- preserve the live OpenStack harness as a separate smoke, not as daemon test
  setup.

Keep the central broker plus pai-sho path as the notebook-routing reference.
Use it again when the brokerless agent has a daemon, durable state, and a clear
status channel.

## Rationale
The central broker path already proved browser notebook behavior. More notebook
traffic tests will not reduce the largest remaining brokerless risk.

The brokerless path has a better OpenStack credential boundary, but it still has
no service shape, no durable local state, no retry model, and no cleanup
reconciler. Those gaps must close before brokerless work adds a transport,
remote notebook routing, or live multi-node cluster behavior.

A local daemon skeleton is the smallest next step that tests the agent boundary
without adding new cloud cost or network risk.

## Implementation Notes
- Reuse the desired-state and result fields from ADR 0003.
- Reuse Ed25519 signing from `scripts/brokerless-openstack-agent-smoke.py` for
  local contract tests.
- Use a fake OpenStack adapter in tests.
- Store local state as JSON.
- Keep state files under a temporary directory during tests.
- Deny all mutation when validation fails.
- Redact credentials, signatures, private keys, Keystone tokens, kubeconfigs,
  tunnel tickets, and replayable signed envelopes from logs and status.
- Keep the daemon skeleton separate from GitOps deployment manifests.

## Consequences
- The next code slice moves from smoke harness to service boundary.
- The next slice can run without OpenStack credentials.
- Freenet remains out of scope until local daemon semantics pass.
- Notebook behavior remains on the central broker plus pai-sho reference path.
- A later decision must choose a desired-state transport after local daemon
  tests pass.

## Related
- `docs/remote-openstack-control-path-comparison.md`
- `docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`
- `docs/decisions/0003-brokerless-user-agent-architecture.md`
- `docs/brokerless-openstack-agent-smoke.md`
- `docs/remote-kairos-pai-sho-jupyterhub-smoke.md`
- GitLab work item: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
