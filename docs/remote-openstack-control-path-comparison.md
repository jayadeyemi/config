# Remote OpenStack Control Path Comparison

## Purpose
Compare the two tested control paths before the next implementation slice.

This document does not approve production remote spawning.

## Current Evidence
| Path | Evidence | Strongest Result | Main Gap |
|---|---|---|---|
| Central broker plus Iroh/pai-sho | `scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh` | Browser notebook behavior passed with no floating IPs | Central broker still owns tunnel tickets, kubeconfigs, lifecycle, and likely project-spawn authority |
| Brokerless user-side agent | `scripts/brokerless-openstack-agent-smoke.py` | One private VM create/delete passed with signed desired state and no Hub-side OpenStack credential | No daemon, no remote coordination channel, no K3s, no Outpost, no notebook route |

## Comparison
| Dimension | Central Broker Plus Pai-Sho | Brokerless User-Side Agent |
|---|---|---|
| OpenStack credential boundary | Broker path must receive, retrieve, or control credentials unless a later delegation layer removes that need | Credentials stay in the user-side agent environment or local secret store |
| Current notebook evidence | Passed browser path and kernel WebSocket smoke on `TRA230023` | Not tested |
| Current IaaS mutation evidence | Creates Kairos/K3s infrastructure and cleans disposable resources | Creates one private Ubuntu Minimal VM and port, verifies tags, deletes both |
| No-floating-IP evidence | Passed K3s and browser notebook smokes with no floating IPs | Passed one-node VM smoke with no floating IP |
| Secret exposure risk | Must protect OpenStack credentials, kubeconfigs, pai-sho tickets, broker tokens, and Outpost keys in one central service boundary | Must protect user-side OpenStack credentials and signing trust in a distributed agent boundary |
| Cleanup authority | Broker can enforce cleanup if it still has credentials and network access | Agent must be online or have local TTL cleanup to enforce cleanup |
| User experience | Central Hub can keep the most control over spawn status and routes | Hub depends on agent liveness and status reporting |
| Multi-IaaS fit | Broker adapters can support more clouds, but each adapter increases central secret scope | Agent adapters can support more clouds without sending credentials to the Hub |
| Production readiness | Closer to notebook behavior, but still blocked on threat review and broker-owned ticket lifecycle | Better credential boundary, but needs daemon, durable state, and notebook routing proof |

## Decision Bias
Use the central broker plus pai-sho path when the next question is notebook
traffic, Outpost behavior, or Central Hub UX.

Use the brokerless user-side agent path when the next question is credential
ownership, signed desired state, request policy, cleanup, and multi-IaaS
control.

The next implementation slice should advance the brokerless path because the
central broker path already has notebook proof and the brokerless path now has
only a one-node smoke. The next slice should not run more live OpenStack first.
It should turn the in-process smoke into a daemon-shaped local service with
contract tests.

## Next Slice
Build a brokerless user-agent daemon skeleton that runs only local tests.

Required behavior:

- expose a local HTTP API on `127.0.0.1`;
- accept a signed desired-state envelope;
- validate signature, expiry, replay, project, backend, action, TTL, and
  no-floating-IP policy;
- write desired and observed state to a local state file;
- return redacted result JSON;
- run cleanup reconciliation against a fake OpenStack adapter;
- keep real OpenStack calls out of the daemon skeleton tests.

Do not add Freenet, Iroh, JupyterHub, Outpost, K3s, Kairos, or live OpenStack to
this next slice.

## Open Production Questions
- How should the Central Hub bind a Hub user to a user-side agent identity?
- Which transport should carry desired state after local HTTP tests pass?
- How should the Hub display spawn state when the agent is offline?
- Which component owns notebook routing when the agent owns infrastructure?
- Can local TTL cleanup satisfy operator cleanup requirements when the Hub has
  no project credentials?
- Should the broker path remain the notebook-routing reference while the
  brokerless path matures?

## Related
- `docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`
- `docs/decisions/0003-brokerless-user-agent-architecture.md`
- `docs/decisions/0004-next-remote-openstack-control-path.md`
- `docs/brokerless-openstack-agent-smoke.md`
- `docs/remote-kairos-pai-sho-jupyterhub-smoke.md`
- `scripts/brokerless-openstack-agent-smoke.py`
- `scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`
