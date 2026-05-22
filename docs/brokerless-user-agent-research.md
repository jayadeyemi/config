# Brokerless User-Agent Remote OpenStack Research

## Purpose
Define the smallest brokerless path that can test user-side control of
OpenStack credentials without expanding the JupyterHub prototype blast radius.

This document supports Decision 0003. It is research and prototype planning. It
does not approve production remote spawning.

## Current Decision
Run a brokerless user-agent architecture track in parallel with the central
broker path.

The central broker path keeps the current JupyterHub smoke evidence. The
brokerless path starts with one live node-launch smoke that proves credential
ownership, request validation, tagging, cleanup, and audit shape.

## Model
The Central Hub emits desired state. A user-side agent reconciles that state in
the user's own OpenStack project.

The Hub does not store user project application credentials. The agent stores
those credentials locally, validates signed requests, calls OpenStack, reports
observed state, and cleans up resources that it owns.

The coordination channel is replaceable. Candidate channels include:

- Freenet contract plus delegate;
- Iroh document or direct channel;
- HTTPS callback service;
- local polling against a Hub API;
- another user-approved IaaS control channel.

The transport must not change the policy contract. The agent must deny a
request that fails signature, identity, project, TTL, or no-floating-IP checks
before any OpenStack mutation.

## Freenet Fit
Freenet is a candidate because its components map well to this control split:

- Contracts can hold shared state that many participants read or update.
- Delegates run on the user's side, store private data, and act through message
  interfaces.
- User interfaces can request actions without receiving the delegate's secrets.

This maps to a possible prototype:

- A contract stores desired notebook runtime requests and observed status.
- A delegate stores or reaches local OpenStack credentials.
- The delegate validates a signed request and performs allowed OpenStack calls.
- The Hub reads observed state and maps it back to spawn UX.

Open risk: validate Freenet maturity, identity binding, deployment model, and
operational fit before Freenet carries real project credentials or production
cleanup obligations.

References:

- Freenet components overview: https://freenet.org/resources/manual/components/
- Freenet contracts: https://freenet.org/resources/manual/components/contracts/
- Freenet delegates: https://freenet.org/build/manual/components/delegates/

## First Live Slice
Use `TRA230023` for the first brokerless live smoke. It is the preferred
ephemeral project for this work.

Scope:

- one Ubuntu Minimal VM;
- one private network;
- no floating IP;
- no K3s;
- no Kairos;
- no JupyterHub;
- no Outpost;
- no browser notebook;
- default cleanup after the create/read/delete cycle.

Success criteria:

- The agent refuses unsigned desired state.
- The agent refuses a request with `no_floating_ip=false`.
- The agent creates one private VM only after a valid signed request.
- The agent tags all resources that it creates.
- The agent returns observed server state with no credentials in output.
- The agent deletes the VM and owned helper resources.
- OpenStack read-back finds no matching owned resources after cleanup.

## Desired-State Draft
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

The signed envelope must include:

- payload digest;
- signer identity;
- issued-at time;
- expiry time;
- nonce or request ID;
- signature;
- key ID.

The agent must record consumed request IDs to prevent replay.

## Result Draft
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

Allowed result states for the first smoke:

- `denied`;
- `accepted`;
- `creating`;
- `created`;
- `deleting`;
- `deleted`;
- `failed`.

## Threat Model Delta
The brokerless design reduces central credential exposure. The Hub does not need
to receive the user's OpenStack application credential secret.

The user-side agent becomes a critical trust boundary. If an attacker
compromises it, the attacker can use the local application credentials within
the granted permissions.

Signed desired state introduces replay and tamper risk. The agent must verify
expiry, nonce, signature, project, action, TTL, and no-floating-IP policy before
mutation.

Disconnected agents create cleanup risk. The Hub can request cleanup, but the
agent must perform the mutation. The first smoke must prove local TTL cleanup in
addition to Hub-requested cleanup.

Transport choice affects availability and audit. Freenet, Iroh, HTTPS, and
polling each need separate failure-mode tests before production use.

## Audit Events
The first agent smoke should emit these redacted events:

- `request_received`;
- `request_denied`;
- `signature_verified`;
- `preflight_started`;
- `preflight_passed`;
- `resource_create_started`;
- `resource_create_observed`;
- `resource_delete_started`;
- `resource_delete_observed`;
- `cleanup_readback_passed`;
- `request_failed`.

Each event should include:

- `request_id`;
- `project_id`;
- `hub_user_hash`;
- `action`;
- `backend`;
- `state`;
- `resource_ids` when safe;
- no credential values.

## Open Questions
- Which identity binds the Hub user to the user-side agent?
- Which signing key format and trust root should the first smoke use?
- Can Freenet delegate identity and contract state provide enough attribution
  for this workflow?
- How does the Hub show actionable spawn state when the agent is offline?
- How can the Hub verify cleanup if the user-side agent is unavailable?
- Does the agent run on the user's workstation, a project VM, a central
  managed device, or all three?
- How does browser notebook routing work if the user-side agent owns the
  remote infrastructure?

## Next Smoke Checklist
- [x] Add a brokerless agent smoke harness.
- [x] Add local unsigned-request denial test.
- [x] Add local tampered-request denial test.
- [x] Add local `no_floating_ip=false` denial test.
- [x] Add read-only OpenStack preflight for `TRA230023`.
- [x] Add live mutation gate for `TRA230023`.
- [x] Create one private Ubuntu Minimal VM from a pinned image UUID.
- [x] Verify tags by OpenStack read-back.
- [x] Delete the VM and owned resources.
- [x] Verify cleanup by OpenStack read-back.
- [x] Scan logs and output for credential markers.
- [x] Record evidence in the implementation plan and GitLab work item #21.

## Smoke Evidence
- Local denial tests passed for unsigned, tampered, expired, replayed,
  project-mismatched, and `no_floating_ip=false` desired state.
- Read-only OpenStack preflight passed for `TRA230023` with image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`, flavor `m3.small`, and network
  `b1bca63f-e34b-47e5-bf96-565515f38326`.
- Live smoke created private server
  `a0c62245-63b4-4d30-91d3-463d011b1f9d` and private port
  `4306b286-c909-49ab-bfd0-2e8d6147f5c4` with no floating IP.
- The harness verified ownership tags by OpenStack read-back while the server
  and port existed.
- Cleanup read-back found no `js2-brokerless-agent-20260522141558` servers or
  ports.
- Changed-file secret-pattern scan returned no matches.
- GitLab work item #21 contains brokerless smoke evidence note `3377263797`.
