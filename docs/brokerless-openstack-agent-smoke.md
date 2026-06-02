# Brokerless OpenStack Agent Smoke

## Purpose
Test the smallest brokerless user-agent control boundary.

The smoke uses a local Central Hub signer and a local user-side agent in one
process. The signer creates signed desired state. The agent validates policy and
performs OpenStack calls with the `TRA230023` application credential.

This smoke does not test K3s, Kairos, JupyterHub, Outpost, Freenet, Iroh, or
browser notebook behavior.

## Run
Local denial tests:

```bash
python3 scripts/brokerless-openstack-agent-smoke.py --local-denial-tests
```

Read-only OpenStack preflight:

```bash
python3 scripts/brokerless-openstack-agent-smoke.py --preflight
```

Live one-node smoke:

```bash
OPENSTACK_SMOKE_CONFIRM=live-brokerless-agent-node \
OPENSTACK_IMAGE_ID=<featured-ubuntu-minimal-image-uuid> \
python3 scripts/brokerless-openstack-agent-smoke.py --live
```

## Safety
- Defaults to `~/.config/openstack/app-cred-codex-tra230023-openrc.sh`.
- Verifies the OpenRC project name is `TRA230023`.
- Requires `OPENSTACK_SMOKE_CONFIRM=live-brokerless-agent-node` for mutation.
- Requires pinned `OPENSTACK_IMAGE_ID` for mutation.
- Creates one private Neutron port and one Nova server.
- Creates no floating IP.
- Uses no SSH keypair.
- Uses no security group on the smoke port.
- Deletes owned server and port by default.
- Tags resources with `js2-brokerless-agent` and `brokerless-agent-smoke`.
- Scopes cleanup read-back to the current smoke prefix.

## Current State
Implemented:

- smoke-only Ed25519 signing;
- canonical signed desired-state JSON;
- local denial tests for unsigned, tampered, expired, replayed,
  project-mismatched, and `no_floating_ip=false` requests;
- read-only OpenStack preflight for project, image, network, flavor, compute
  quota, RAM quota, and port quota;
- gated live create/delete of one private Ubuntu Minimal VM;
- cleanup read-back for owned server and port names.

Passed live evidence:

- Local denial tests passed for unsigned, tampered, expired, replayed,
  project-mismatched, and `no_floating_ip=false` desired state.
- Read-only preflight passed for `TRA230023` with image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`, flavor `m3.small`, and network
  `b1bca63f-e34b-47e5-bf96-565515f38326`.
- Live smoke created private server
  `a0c62245-63b4-4d30-91d3-463d011b1f9d` and private port
  `4306b286-c909-49ab-bfd0-2e8d6147f5c4`.
- The harness verified ownership tags by OpenStack read-back while the server
  and port existed.
- Cleanup read-back found no `js2-brokerless-agent-20260522141558` servers or
  ports.
- Changed-file secret-pattern scan returned no matches.
- GitLab work item #21 contains brokerless smoke evidence note `3377263797`.

Track evidence in `docs/central-hub-remote-openstack-implementation-plan.md`
and GitLab work item #21.
