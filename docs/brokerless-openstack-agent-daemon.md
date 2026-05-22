# Brokerless OpenStack Agent Daemon Skeleton

## Purpose
Test the brokerless user-agent service boundary without live OpenStack.

The daemon skeleton listens on `127.0.0.1`, accepts signed desired state,
persists redacted request state, returns redacted status, and reconciles fake
resources through a fake OpenStack adapter.

This skeleton does not test Freenet, Iroh, K3s, Kairos, JupyterHub, Outpost,
browser behavior, or real OpenStack calls.

## Run
Contract tests:

```bash
python3 scripts/brokerless-openstack-agent-daemon.py --run-contract-tests
```

Manual local server:

```bash
python3 scripts/brokerless-openstack-agent-daemon.py \
  --serve \
  --state-file /tmp/brokerless-agent-state.json
```

## API
`POST /v1/desired-state`

- Accepts a signed desired-state envelope.
- Denies invalid envelopes before mutation.
- Returns redacted result JSON.

`GET /v1/requests/{request_id}`

- Returns redacted status for one request.
- Does not return the signed envelope or signature.

`POST /v1/reconcile`

- Deletes expired fake resources.
- Marks expired requests as `deleted`.

## Current State
Implemented:

- loopback-only HTTP server;
- signed desired-state validation through the brokerless smoke validator;
- local JSON state file;
- fake OpenStack adapter;
- redacted status response;
- cleanup reconciliation for expired fake resources;
- contract tests for valid create/status, denial policy, replay denial, and
  fake cleanup.

Track evidence in `docs/central-hub-remote-openstack-implementation-plan.md`
and GitLab work item #21.
