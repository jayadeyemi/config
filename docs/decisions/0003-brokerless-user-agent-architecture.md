# Decision 0003: Brokerless User-Agent Remote OpenStack Architecture

## Status
Accepted for Research (2026-05-22)

## Context
The current Central Hub remote OpenStack prototype assumes a central broker.
That broker owns the project-spawn workflow, receives or retrieves project
credentials, provisions user-project infrastructure, and connects the Central
Hub to a remote JupyterHub Outpost.

A brokerless path could move OpenStack application credentials out of the
Central Hub boundary. In that model, a user-controlled agent stores the user's
project credentials and reconciles signed desired state from the Hub. The Hub
does not receive project application credentials. The Hub requests a notebook
runtime. The user-side agent decides whether to create, update, or delete IaaS
resources in the user's own project.

Freenet is a candidate coordination substrate because its documentation
separates shared state in contracts from private user-side work in delegates.
The Freenet components overview describes contracts as shared state and
delegates as user agents that can store private data for the user. The delegate
documentation also describes delegates as components that keep secrets inside a
local boundary and act through message interfaces.

Freenet is not approved as a production dependency for this prototype. It is one
candidate behind a transport abstraction.

## Decision
Track a brokerless user-agent architecture in parallel with the central broker
path.

The brokerless track must use these guardrails:

- Keep OpenStack application credentials only in the user-side agent
  environment or local secret store.
- Require signed desired state before any IaaS mutation.
- Deny unsigned, expired, replayed, tampered, or project-mismatched requests.
- Keep the first live proof to one private VM create/delete cycle in
  `TRA230023`.
- Use no floating IPs in the first live proof.
- Treat Freenet as one candidate transport, not as a required component for the
  first live proof.
- Keep all credentials, kubeconfigs, tunnel tickets, and agent secrets out of
  notebook Pods.

The first brokerless live proof after research is a node-launch smoke:

- create one Ubuntu Minimal VM in `TRA230023`;
- tag it as agent-managed;
- verify read-back state;
- delete it;
- verify no matching server, port, keypair, security group, or volume remains.

Do not add K3s, Kairos, JupyterHub, Outpost, or browser-notebook behavior to the
first brokerless smoke. Those steps come after the node-launch control boundary
passes.

## Rationale
The brokerless design reduces central credential exposure. The Central Hub can
request compute without storing user project application credentials.

The design also better matches users who already own IaaS accounts outside the
Central Hub operator boundary. The same desired-state contract could later
target OpenStack, AWS, Azure, institutional clouds, or local clusters through
agent-side adapters.

The tradeoff is operational risk. The user-side agent becomes a high-value
component because it owns credentials and performs mutations. It must have a
small policy surface, local secret controls, explicit request validation,
idempotency, audit logs, cleanup reconciliation, and strong redaction.

The brokerless path also changes availability. If the user-side agent is
offline, the Hub can request cleanup but may not be able to enforce it directly.

## Implementation Notes
Draft desired-state payload:

```json
{
  "schema_version": "v1alpha1",
  "request_id": "uuid-or-ulid",
  "hub_user": "stable-hub-user-id",
  "project_id": "openstack-project-id",
  "action": "create_node",
  "backend": "openstack",
  "flavor": "m3.small",
  "image": "pinned-ubuntu-minimal-image-uuid",
  "network": "private-network-id",
  "ttl_hours": 2,
  "no_floating_ip": true
}
```

Draft agent result payload:

```json
{
  "schema_version": "v1alpha1",
  "request_id": "uuid-or-ulid",
  "state": "created",
  "project_id": "openstack-project-id",
  "resources": [
    {
      "type": "server",
      "id": "openstack-server-id",
      "name": "js2-brokerless-agent-..."
    }
  ],
  "error": null
}
```

The agent must deny a request when:

- the signature is missing or invalid;
- the request has expired;
- the agent has already consumed the request ID;
- `project_id` does not match the configured local project;
- `hub_user` is not bound to the local agent identity;
- `ttl_hours` exceeds the local maximum;
- `no_floating_ip` is not `true`;
- `backend` is not an enabled backend;
- `action` is unknown or disabled.

The agent must tag every resource that it creates:

- `managed-by=js2-brokerless-agent`;
- `request-id`;
- `project-id`;
- `hub-user-hash`;
- `ttl-expiry`.

The agent must redact:

- OpenStack application credentials;
- `clouds.yaml` values;
- Keystone tokens;
- private keys;
- kubeconfigs;
- tunnel tickets;
- signed request material that permits replay.

## Consequences
- The implementation plan now has a brokerless research track.
- The next brokerless implementation step is a minimal live node-launch smoke,
  not a JupyterHub smoke.
- The central broker path remains the only path with current JupyterHub smoke
  evidence.
- A later decision must compare broker-owned pai-sho, broker-owned outbound
  tunnels, and brokerless user-agent control.
- Freenet remains a research candidate until a separate compatibility and
  threat review approves it for prototype use.

## Related
- `docs/central-hub-remote-openstack-implementation-plan.md`
- `docs/brokerless-user-agent-research.md`
- `docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`
- Freenet components overview: https://freenet.org/resources/manual/components/
- Freenet contracts: https://freenet.org/resources/manual/components/contracts/
- Freenet delegates: https://freenet.org/build/manual/components/delegates/
- GitLab work item: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
