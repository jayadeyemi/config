---
schema_version: 1
plan_id: central-hub-remote-openstack
title: Central Hub Remote OpenStack Project Spawning
status: active
created_at_utc: 2026-05-21T02:04:43Z
updated_at_utc: 2026-06-04T17:25:50Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/central-hub-remote-openstack-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
---

# Central Hub Remote OpenStack Project Spawning

## Summary

Build a gated prototype that lets the Jetstream2 Community Hub spawn a
CPU-only JupyterHub single-user server in an OpenStack project.

2026-06-02 update: v1 uses one fixed backend. Route all pilot notebook spawns
to `TRA230023`, do not check allocation membership, and keep per-user project
selection as future work.

2026-06-04 backlog update: treat JupyterHub Outpost as a reusable
project-hosted compute-plane endpoint, not as a Community-Hub-only backend.
The Community Hub can use a least-privilege client credential on each Outpost.
A host project can also run its own Hub frontend against the same Outpost, and
an Outpost can run outside Jetstream2, including on commercial cloud
Kubernetes.

The first backend uses a featured Jetstream2 Ubuntu Minimal image as the VM
base. The project compute broker provisions Ubuntu Minimal VMs, bootstraps
Kairos or direct K3s plus EdgeVPN through cloud-init, deploys JupyterHub
Outpost into the remote cluster, and asks Outpost/KubeSpawner to start the
single-user Pod.

This plan is documentation and threat-model work first. No live OpenStack
mutation is allowed until the threat model is reviewed and the operator
approves the first live spike.

## Problem

The Community Hub can run single-user servers in the Hub cluster. It does not
yet have a controlled path to run single-user servers against a user's own
OpenStack project quota.

Per-project JupyterHub deployments require project teams to learn and operate
JupyterHub, Kubernetes, Magnum, storage, authentication, and GitOps. A central
remote-spawn path could reduce that burden, but it creates high-risk controls:
authorization, credential isolation, tunnel exposure, quota protection, audit
logging, and cleanup of billable resources.

## Success Criteria

- [ ] Future: The Central Hub lists only OpenStack projects the authenticated user is allowed to use.
- [ ] V1 routes all remote notebook spawns to `TRA230023`.
- [ ] V1 does not run allocation membership checks before spawn.
- [ ] V1 uses `m3.medium` by default and rejects flavors below `2` vCPU or `8192` MiB RAM.
- [x] V1 binds static CephFS/Manila home storage in the remote K3s cluster.
- [x] V1 proves `/home/jovyan` persistence and two-user isolation through `subPath: {safe_username}`.
- [x] The local two-Kind smoke proves a central Hub can spawn one notebook through a remote Outpost.
- [x] The one-VM OpenStack K3s smoke proves a central Hub can spawn one notebook through a remote Outpost in a sacrificial OpenStack project.
- [ ] The Central Hub can spawn one CPU-only notebook server into a sacrificial user OpenStack project.
- [ ] The notebook is reachable only through the Central Hub route.
- [ ] The notebook is not reachable through broad public ingress in the user project.
- [ ] The user notebook cannot read OpenStack credentials.
- [ ] The user notebook cannot read EdgeVPN tokens.
- [ ] The user notebook cannot read kubeconfigs.
- [ ] The user notebook cannot read broker tokens.
- [ ] The user notebook cannot read Outpost service keys.
- [ ] The broker can stop a session and delete all tagged resources it created.
- [ ] The reconciler can find and clean orphaned tagged resources after broker restart.
- [ ] Audit logs can reconstruct one session lifecycle without exposing secrets.
- [ ] Ten spawn/stop cycles complete with zero leaked credentials.
- [ ] Ten spawn/stop cycles complete with zero unmanaged billable resources.
- [ ] Operators can disable remote spawning globally.
- [ ] Operators can disable remote spawning for one project.
- [ ] Future: A host project can register a project-hosted Outpost with the
  Community Hub without giving the Community Hub cloud-admin credentials.
- [ ] Future: A project-owned Hub frontend can use the same project-hosted
  Outpost as the Community Hub through a separate client credential.
- [ ] Future: A non-Jetstream2 Kubernetes cluster can implement the minimum
  Outpost contract.
- [x] A brokerless user-side agent can create and delete one private VM in
  `TRA230023` from signed desired state without exposing OpenStack credentials
  to the Central Hub.

## Out Of Scope

- Production rollout.
- GPU and MIG profiles.
- New home-storage migration or fresh empty home directories.
- Shared dataset mounts.
- Automated OpenStack project creation.
- Importing a Kairos image into Glance.
- Broad public ingress into user projects.
- Replacing existing Magnum-based per-project JupyterHub deployments.
- Running live OpenStack mutations before threat-model review.
- Allocation membership checks for the v1 `TRA230023` pilot.
- Autoscaling the `TRA230023` K3s backend in v1.

## Constraints

- Use a dedicated repo-adjacent worktree under `/home/exouser/dev/js2/hubs/worktrees`.
- Preserve the dirty primary checkout at `/home/exouser/dev/js2/hubs/config`.
- Keep this plan updated after each small implementation step.
- Record exact validation evidence in this file and in GitLab issue #21.
- Include LLM Agent Disclosure in any MR created by Codex.
- Use the featured Jetstream2 Ubuntu Minimal image as the VM base for the first spike.
- Pin the Ubuntu Minimal image by OpenStack image UUID before live testing.
- Install or configure Kairos or direct K3s plus EdgeVPN during VM bootstrap.
- Keep the first spike CPU-only.
- Keep project credentials, EdgeVPN tokens, kubeconfigs, broker tokens, and Outpost keys out of user Pods.
- Tag every broker-created OpenStack resource for ownership and cleanup.
- Treat any failed remote mutation as failed until read-back proves desired state.
- Use the temporary SSH reverse tunnel only for the one-VM smoke. Do not treat
  it as the production Hub-to-Outpost network design.
- Extend the existing GitLab work item #21 outline; do not replace it with a
  parallel plan.
- Route all v1 pilot notebook spawns to `TRA230023`.
- Use `m3.medium` as the default notebook backend flavor.
- Allow `m3.quad` only as the minimum fallback notebook backend flavor.
- Reject backend flavors below `2` vCPU or `8192` MiB RAM.
- Provide at least `200 GiB` container image storage on K3s nodes.
- Keep max active remote notebooks at `2` until live capacity evidence changes
  the cap.
- Install CephFS CSI and bind a static Manila/CephFS PV/PVC before enabling
  remote spawning.
- Mount `/home/jovyan` with `subPath: {safe_username}` and create no dynamic
  user PVCs.
- Treat each project-hosted Outpost as infrastructure controlled by the host
  project.
- Let the host project choose node count, node size, storage size, storage
  backend, image allow-list, max active notebooks, and accepted Hub clients.
- Store one least-privilege client credential per Hub frontend and per Outpost.
- Do not give the Community Hub cloud-admin credentials for a host project.
- Do not mount Outpost client credentials, route credentials, kubeconfigs, Hub
  service tokens, or cloud credentials into user notebook Pods.
- Scope future multi-frontend home-directory paths by Hub client and stable
  user identity. Keep the existing `TRA230023` home layout backward-compatible.

## Parts

### Part 1: Durable Plan And Threat Model

Goal: Create the canonical local implementation plan and define the first
security controls before any live mutation.

Status: blocked

Red Test:
- A reviewer can identify at least one critical risk with no owner,
  mitigation, validation, or kill criterion.

Green Test:
- Every critical risk has an owner, mitigation, validation, and kill criterion.
- GitLab issue #21 links to this plan and records validation evidence.

Steps:
- [x] Create a dedicated worktree and branch from `origin/main`.
- [x] Add this durable implementation plan.
- [x] Document identity confusion risk.
- [x] Document cross-project spawn risk.
- [x] Document OpenStack credential leakage risk.
- [x] Document EdgeVPN token leakage risk.
- [x] Document kubeconfig and Outpost service-key leakage risk.
- [x] Document tunnel exposure risk.
- [x] Document quota exhaustion risk.
- [x] Document orphaned VM, port, floating IP, volume, and security group risk.
- [x] Document cleanup failure risk.
- [x] Define owner, mitigation, validation, and kill criterion for each critical risk.
- [ ] Review threat model before any live OpenStack mutation.
- [x] Update GitLab issue #21 with Part 1 evidence.

Validation/Evidence:
- `python3 /home/exouser/.agents/skills/implementation-plan/scripts/plan_doc.py validate docs/central-hub-remote-openstack-implementation-plan.md` passed with `valid: true`.
- `git diff --check` passed.
- Required-section `rg` found all required plan sections.
- Secret-marker `rg` returned no matches after removing the self-matching example command.

### Part 1A: Two-Kind Outpost Smoke

Goal: Prove the smallest remote-spawn path without OpenStack, Kairos, K3s on a
VM, EdgeVPN, quota, or production auth.

Status: complete

Red Test:
- An unauthenticated request to the remote Outpost spawn endpoint is denied.

Green Test:
- A central Hub running in one Kind cluster spawns one single-user Pod through
  Outpost in a second Kind cluster.
- The Hub cluster contains zero single-user Pods for the smoke user.
- The remote notebook Pod receives no OpenStack, EdgeVPN, kubeconfig, or
  Outpost auth environment variables.

Steps:
- [x] Add an operator smoke document for the two-Kind slice.
- [x] Add a repeatable `scripts/remote-outpost-kind-smoke.sh` harness.
- [x] Pin the JupyterHub chart version used by the smoke.
- [x] Pin the JupyterHub Outpost chart version used by the smoke.
- [x] Pin `jupyterhub-outpostspawner`.
- [x] Pin `jupyterhub-kubespawner`.
- [x] Pin the Hub sync Kubernetes Python client to a version that sends the in-cluster service-account token.
- [x] Build a local Hub image that contains `OutpostSpawner` and `openssh-client`.
- [x] Deploy JupyterHub Outpost with `KubeSpawner` on the remote Kind cluster.
- [x] Configure the Hub to call the remote Outpost API through NodePort.
- [x] Configure the Hub to create the Outpost SSH tunnel through NodePort.
- [x] Add the unauthenticated Outpost denial check.
- [x] Add the required Outpost `minimal` flavor selection.
- [x] Use a named Hub server so the Outpost service path is non-empty.
- [x] Add the remote Pod placement check.
- [x] Add the Hub-cluster no-user-Pod check.
- [x] Add the forbidden environment variable check.
- [x] Add the stop-and-delete check for the remote notebook Pod.
- [x] Run `bash -n scripts/remote-outpost-kind-smoke.sh`.
- [x] Run the two-Kind smoke on local Docker.
- [x] Record smoke evidence in GitLab issue #21.

Validation/Evidence:
- `bash -n scripts/remote-outpost-kind-smoke.sh` passed.
- `RECREATE_CLUSTERS=1 KEEP_CLUSTERS=1 scripts/remote-outpost-kind-smoke.sh` passed.
- Smoke output reported `pod/jupyter-remote-kind-user--remote condition met`.
- Smoke output reported `Smoke test PASSED`.
- Smoke output reported Hub cluster `kind-js2-central-hub-kind`.
- Smoke output reported remote cluster `kind-js2-remote-user-kind`.
- Smoke output reported remote Pod image `quay.io/jupyter/minimal-notebook:python-3.13.12`.
- `kind get clusters` returned `No kind clusters found.` after cleanup.
- Secret-pattern `rg` scans returned no matches for private keys, raw
  kubeconfigs, literal OpenStack password values, literal Hub API token values,
  or literal generated password values. The smoke generates local-only Outpost
  and proxy secrets at runtime and verifies they do not reach the notebook
  environment.

### Part 1B: One-VM OpenStack K3s Outpost Smoke

Goal: Prove the same central-Hub-to-remote-Outpost spawn path on one
disposable Ubuntu Minimal OpenStack VM with direct K3s.

Status: complete

Red Test:
- A live OpenStack run is denied unless the operator supplies
  `OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s` and a pinned image UUID.

Green Test:
- A local central Hub running in Kind spawns one single-user Pod through
  Outpost in the remote OpenStack K3s cluster.
- The Hub Kind cluster contains zero single-user Pods for the smoke user.
- The remote notebook Pod receives no OpenStack, EdgeVPN, kubeconfig, or
  Outpost auth environment variables.
- Default cleanup removes the VM, floating IP, keypair, security group, and
  local Kind Hub cluster.

Steps:
- [x] Add an operator smoke document for the OpenStack K3s slice.
- [x] Add a repeatable `scripts/remote-outpost-openstack-k3s-smoke.sh` harness.
- [x] Require a pinned OpenStack image UUID.
- [x] Require explicit live OpenStack confirmation.
- [x] Add read-only OpenStack preflight mode.
- [x] Check OpenStack image, flavor, network, public network, and quota before mutation.
- [x] Create a temporary OpenStack keypair.
- [x] Create a temporary security group restricted to the runner source CIDR.
- [x] Create one disposable Ubuntu Minimal VM.
- [x] Install direct K3s through cloud-init.
- [x] Access the K3s API through an SSH local tunnel instead of public `6443`.
- [x] Deploy JupyterHub Outpost with `KubeSpawner` on remote K3s.
- [x] Add the unauthenticated Outpost denial check.
- [x] Start a local central Hub in Kind with `OutpostSpawner`.
- [x] Add a temporary SSH reverse tunnel so remote Outpost can call the local Hub API.
- [x] Add the remote Pod placement check.
- [x] Add the Hub-cluster no-user-Pod check.
- [x] Add the forbidden environment variable check.
- [x] Add the stop-and-delete check for the remote notebook Pod.
- [x] Run `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh`.
- [x] Run the read-only OpenStack preflight.
- [x] Run the live one-VM OpenStack K3s smoke.
- [x] Verify default cleanup removed OpenStack and Kind resources.
- [x] Record smoke evidence in GitLab issue #21.

Validation/Evidence:
- `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh` passed.
- Read-only preflight passed with pinned image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`, flavor `m3.small`,
  network `85dfa932-0e9f-44e7-a45d-10799dceb3ad`, and source CIDR
  `149.165.156.187/32`.
- OpenStack emitted a non-fatal `403` warning for flavor access metadata during
  `flavor show`; the flavor facts and quota checks still completed.
- Live smoke passed with server `js2-outpost-smoke-20260521052224`, floating IP
  `149.165.152.147`, remote K3s node `10.4.129.173`, and remote Pod
  `jupyter-remote-openstack-user--remote`.
- Smoke output reported `OpenStack K3s smoke PASSED`.
- Smoke output reported remote Pod image
  `quay.io/jupyter/minimal-notebook:python-3.13.12`.
- Cleanup read-back returned no `js2-outpost-smoke` servers, no tagged smoke
  floating IPs, no tagged smoke security groups, no smoke keypairs, and
  `No kind clusters found.`
- GitLab issue #21 contains Part 1B checklist and evidence note `3370858972`.

### Part 2: Authorization Design And Tests

Goal: Keep per-user OpenStack project authorization documented while it is
explicitly deferred for the v1 `TRA230023` pilot.

Status: complete

Red Test:
- An authenticated Hub user who is not authorized for a project cannot trigger
  any OpenStack mutation.

Green Test:
- V1 spawn code uses only the fixed `TRA230023` backend and performs no
  allocation membership check.
- Future project-selection code lets an authorized test user see only allowed
  project IDs.

Steps:
- [ ] V1: keep `Hub user -> Keystone project membership` out of the spawn path.
- [ ] Future: implement `Hub user -> Keystone project membership` check.
- [ ] Prefer direct OIDC plus Keystone validation from hubs/config#4.
- [ ] Use a signed explicit allowlist only as a temporary spike fallback.
- [ ] Keep authorization cache TTL at or below `15m`.
- [ ] Deny spawn before any OpenStack call when authorization fails.
- [ ] Record authorization decisions without raw tokens or unnecessary claims.

Validation/Evidence:
- Pending.

### Part 3: Broker Skeleton

Goal: Add the project compute broker service with strict ownership boundaries.

Status: pending

Red Test:
- Repeated create requests can create duplicate VMs.

Green Test:
- Repeated request with the same idempotency key returns the same session.

Steps:
- [ ] Add project compute broker service.
- [ ] Add auth adapter.
- [ ] Add OpenStack adapter.
- [ ] Add Ubuntu Minimal bootstrap adapter.
- [ ] Add Outpost adapter.
- [ ] Add state-store adapter.
- [ ] Add idempotency keys for `POST /v1/sessions`.
- [ ] Store desired and observed session state.
- [ ] Store desired and observed cluster state.
- [ ] Store desired and observed VM state.
- [ ] Store cleanup leases.
- [ ] Define session state enum: `requested`, `authorizing`, `preflight`, `vm_create`, `bootstrap`, `cluster_ready`, `outpost_ready`, `spawning`, `running`, `stopping`, `deleted`, `failed`, `orphaned`.

Validation/Evidence:
- Pending.

### Part 4: OpenStack Preflight

Goal: Validate all project inputs before the broker creates resources.

Status: pending

Red Test:
- An image name without a pinned UUID is rejected.

Green Test:
- A valid project returns a capacity summary with exact image, flavor, network,
  and quota facts.

Steps:
- [ ] Check OpenStack token for project credential.
- [ ] Verify selected project ID and name.
- [ ] Verify pinned featured Ubuntu Minimal image UUID.
- [ ] Verify allowed flavor IDs.
- [ ] Verify network and subnet.
- [ ] Verify required security group.
- [ ] Verify floating IP policy.
- [ ] Verify compute quota.
- [ ] Verify volume quota.
- [ ] Verify port quota.
- [ ] Verify floating IP quota.
- [ ] Return capacity summary before spawn.
- [ ] Deny spawn if projected quota exceeds configured limits.

Validation/Evidence:
- Pending.

### Part 5: Ubuntu Minimal Bootstrap

Goal: Provision remote Ubuntu Minimal VMs and bootstrap the remote cluster.

Status: pending

Red Test:
- Missing EdgeVPN token fails bootstrap and creates no public notebook path.

Green Test:
- Controller and worker become Ready in one remote cluster.

Steps:
- [ ] Create controller VM from pinned Ubuntu Minimal image.
- [ ] Create worker VM from pinned Ubuntu Minimal image.
- [ ] Install only pinned packages and bootstrap artifacts through cloud-init.
- [ ] Install and configure Kairos, if the install path works from Ubuntu Minimal.
- [ ] Use direct K3s plus EdgeVPN if Kairos requires image-build semantics.
- [ ] Configure cluster ID.
- [ ] Configure VM role.
- [ ] Configure EdgeVPN token.
- [ ] Configure bootstrap endpoint.
- [ ] Store no secrets in user-readable paths.
- [ ] Fail closed when required token or bootstrap config is missing.
- [ ] Publish bootstrap phase status to broker.

Validation/Evidence:
- Pending.

### Part 6: Kairos, K3s, EdgeVPN, And Iroh/Pai-Sho Validation

Goal: Decide whether the backend stays Kairos-based and which no-floating-IP
introduction path can support notebook traffic.

Status: blocked

Red Test:
- Cluster bootstrap timeout marks the session failed and starts cleanup.

Green Test:
- `kubectl get nodes` shows Ready remote K3s nodes through the selected
  no-floating-IP introduction path.
- Browser notebook behavior passes through the same path without broad public
  ingress.

Steps:
- [x] Add a two-project no-floating-IP Kairos, K3s, and EdgeVPN smoke harness.
- [x] Validate read-only preflight against `CCR190024` and `TRA230023`.
- [x] Validate attached-volume Kairos installation from Ubuntu Minimal.
- [x] Preserve UEFI/Q35 boot metadata on blank Kairos boot volumes.
- [x] Verify the installed Kairos OEM config persists hostname, K3s, EdgeVPN, and SSH key settings.
- [x] Verify the final Kairos VM boots and SSH listens on the private project network after same-security-group ingress is allowed.
- [x] Diagnose K3s inactive state on the Kairos p2p provider path.
- [x] Validate direct K3s plus manual static-address EdgeVPN service startup on Kairos.
- [ ] Validate EdgeVPN peer discovery and operator reachability with no floating IPs.
- [ ] Validate `kubectl get nodes` through EdgeVPN.
- [ ] Validate browser notebook behavior after K3s and EdgeVPN pass.
- [ ] Validate Kairos-on-Ubuntu installation path on Jetstream2 Ubuntu Minimal.
- [x] Validate direct K3s plus EdgeVPN fallback bootstrap on both test projects.
- [ ] Validate direct K3s plus EdgeVPN fallback remote access with the same broker API.
- [x] Add a no-floating-IP Kairos, K3s, and Iroh/pai-sho smoke harness.
- [x] Add an operator document for the Iroh/pai-sho smoke path.
- [x] Add a private-only artifact helper VM so the harness does not depend on
  final Kairos VM console output for tickets and diagnostics.
- [x] Validate read-only Iroh/pai-sho preflight against `CCR190024` and `TRA230023`.
- [x] Validate TRA-only `kubectl get nodes` through Iroh/pai-sho.
- [x] Validate CCR and TRA `kubectl get nodes` through Iroh/pai-sho.
- [x] Validate TRA browser notebook behavior through Iroh/pai-sho plus `kubectl port-forward`.
- [x] Compare Iroh/pai-sho risk against EdgeVPN relay or broker-controlled tunnel options.
- [x] Decide backend implementation after live spike evidence.
- [ ] Measure bootstrap duration.
- [ ] Measure EdgeVPN reconnect behavior.
- [ ] Measure Iroh/pai-sho reconnect behavior.
- [ ] Measure tunnel latency.
- [ ] Measure tunnel CPU overhead.
- [ ] Fail production gate if tunnel performance makes notebook use materially worse.

Validation/Evidence:
- `bash -n scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh` passed.
- `PREFLIGHT_ONLY=1 scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh` passed for
  `CCR190024` and `TRA230023` with no floating IP allocation.
- Direct `kairos-agent manual-install --device auto` against the running Ubuntu
  root disk failed closed with `target device /dev/sda has mounted partitions`.
- Attached-volume install initially failed at partition-label discovery with
  `Failed finding partition COS_GRUB by partition label`; mounting host
  `/run/udev` into the installer container fixed the install marker gate.
- Blank Cinder boot volumes initially had no image metadata. Adding
  `hw_firmware_type=uefi`, `hw_machine_type=q35`, `hw_disk_bus=scsi`, and
  `hw_scsi_model=virtio-scsi` let the final Kairos VM boot.
- Offline volume inspection verified `COS_GRUB`, `COS_OEM`, `COS_RECOVERY`,
  `COS_STATE`, and `COS_PERSISTENT` partitions and redacted `90_custom.yaml`
  with hostname, K3s, p2p, and network token fields.
- No-FIP private-network helper verified the TRA Kairos VM answered ICMP and
  SSH on the project network; `6443` stayed closed.
- Private SSH diagnostics showed `edgevpn@kairos.service` active and
  `kairos-agent.service` active, but `k3s.service` inactive with no journal
  entries.
- Kairos provider logs repeatedly reported `Not enough nodes` and
  `Failed applying rolemasternode doesn't have an ip yet`.
- Enabling EdgeVPN DHCP in Kairos p2p config and on the local operator did not
  make the nodes appear in the local EdgeVPN API before the run was stopped.
- Replacing the Kairos p2p provider path with direct single-node K3s and a
  manual `js2-edgevpn.service` proved both boot services can start on Kairos:
  `CCR190024` reported `K3S_ACTIVE=active` and `EDGEVPN_ACTIVE=active`;
  `TRA230023` reported `K3S_ACTIVE=active` and `EDGEVPN_ACTIVE=active`.
- Same-security-group ingress was required for no-FIP private diagnostics.
  Without it, a TRA diagnostic helper timed out on SSH to `10.1.228.194`.
- EdgeVPN still did not connect the local operator to the private-only VMs.
  The local API showed only the operator address `10.245.0.10`. CCR announced
  only private addresses such as `10.0.49.42`; TRA announced only private
  addresses such as `10.1.228.194`.
- Inference: cross-project no-floating-IP EdgeVPN needs a reachable relay,
  bootstrap peer, public rendezvous path, or broker-controlled outbound tunnel.
  Private OpenStack tenant addresses alone are not routable between projects or
  from the operator host.
- Cleanup read-back returned no `js2-kairos-edgevpn` servers, volumes,
  security groups, keypairs, Docker containers, or local disposable smoke keys.
- Added `scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh` to test the next
  introduction path with no floating IPs. The harness installs Kairos onto
  blank Cinder volumes from Ubuntu Minimal helper VMs, starts direct K3s, starts
  `pai-sho`, extracts smoke-only `pai-sho` tickets and kubeconfigs from console
  logs, and optionally deploys a simple JupyterHub on `TRA230023`.
- Added `docs/remote-kairos-pai-sho-jupyterhub-smoke.md` with run commands,
  safety notes, and pending evidence.
- Static validation passed for the Iroh/pai-sho harness and operator document.
- `PREFLIGHT_ONLY=1 scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh` passed
  for `CCR190024` and `TRA230023` with no floating IP allocation. The preflight
  used image `a29b47ac-6a01-4506-8751-367f6360f2f0`; CCR network
  `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`; TRA network
  `b1bca63f-e34b-47e5-bf96-565515f38326`; flavor `m3.small`; and projected
  quota need `4` cores and `12288` MB RAM per selected project after adding the
  private artifact helper.
- OpenStack emitted the known non-fatal `403` warning for flavor access
  metadata during `flavor show`; flavor facts and quota checks still completed.
- First TRA-only live attempt created the private installer VM, installed Kairos
  onto the blank Cinder boot volume, deleted the installer, and booted the final
  Kairos VM. It failed before `kubectl get nodes` because no `pai-sho` ticket or
  kubeconfig marker appeared in the final Kairos console log before timeout.
- Cleanup read-back after the failed TRA-only attempt returned no
  `js2-kairos-pai-sho-20260522054600` servers, volumes, keypairs, or security
  groups in `TRA230023`.
- The harness now creates a private-only Ubuntu artifact helper in the same
  security group. The helper SSHes to the Kairos VM over the private tenant
  network, prints `pai-sho` tickets and kubeconfigs to helper console logs, and
  prints K3s and `js2-pai-sho.service` diagnostics on failure.
- Second TRA-only live attempt proved the artifact helper boots and runs
  cloud-init, but exposed an IP parsing bug. `openstack server show -f json`
  returned structured `addresses`; the helper tried to SSH to the JSON string
  and printed `hostname contains invalid characters`.
- Cleanup read-back after the second TRA-only attempt returned no
  `js2-kairos-pai-sho-20260522061108` servers, volumes, keypairs, or security
  groups in `TRA230023`.
- The harness now parses both structured and string OpenStack `addresses`
  shapes before passing a private IPv4 address to the artifact helper.
- Third TRA-only live attempt passed. The harness installed Kairos from Ubuntu
  Minimal, booted final Kairos in `TRA230023`, collected the K3s kubeconfig and
  `pai-sho` ticket through the private artifact helper, opened a local
  Iroh/pai-sho tunnel, and completed K3s Ready validation.
- Cleanup read-back after the passing TRA-only attempt returned no
  `js2-kairos-pai-sho-20260522063135` servers, volumes, keypairs, or security
  groups in `TRA230023`.
- CCR-plus-TRA live attempt passed. The harness installed Kairos from Ubuntu
  Minimal in both `CCR190024` and `TRA230023`, booted both final private Kairos
  VMs, collected each `pai-sho` ticket and K3s kubeconfig through private
  artifact helpers, opened local Iroh/pai-sho tunnels, and completed K3s Ready
  validation for both clusters.
- Cleanup read-back after the passing CCR-plus-TRA attempt returned no
  `js2-kairos-pai-sho-20260522063900` servers, volumes, keypairs, or security
  groups in either `CCR190024` or `TRA230023`.
- First TRA browser attempt deployed JupyterHub chart `4.3.5`, spawned the
  notebook Pod, and reached the notebook browser path, but the manual kernel
  WebSocket upgrade returned `HTTP/1.1 403 Forbidden`.
- Inference: the WebSocket probe sent an origin without the local forwarded
  port and did not send the authenticated browser cookies. The harness now sends
  `Origin: http://127.0.0.1:${HUB_LOCAL_PORT}`, `Authorization: token ...`, and
  the session cookies on the WebSocket upgrade.
- Cleanup read-back after the failed TRA browser attempt returned no
  `js2-kairos-pai-sho-20260522064905` servers, volumes, keypairs, or security
  groups in `TRA230023`.
- Second TRA browser attempt passed. The harness deployed JupyterHub chart
  `4.3.5`, spawned one notebook Pod, verified the JupyterLab browser path,
  opened a kernel WebSocket, executed `print(6 * 7)`, observed output `42`, and
  deleted the notebook server.
- Cleanup read-back after the passing TRA browser attempt returned no
  `js2-kairos-pai-sho-20260522065834` servers, volumes, keypairs, or security
  groups in `TRA230023`.
- Added decision record
  `docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`.
  Decision: use Iroh/pai-sho as the next prototype introduction path, stop
  EdgeVPN private-only retries until relay/bootstrap design exists, and keep a
  broker-owned outbound tunnel as the preferred production control candidate if
  pai-sho fails threat review or repeatability gates.
- The decision explicitly does not approve production remote spawning. Production
  requires threat review for public relay trust, ticket handling, replay risk,
  broker-owned ticket lifecycle, audit logging, removal of smoke-only artifact
  helpers, and notebook secret isolation.

### Part 6A: Brokerless User-Agent Research Track

Goal: Evaluate a brokerless user-side agent path as a parallel architecture
that keeps OpenStack application credentials outside the Central Hub boundary.

Status: active

Red Test:
- The user-side agent accepts unsigned or tampered desired state.
- The Central Hub needs the user's OpenStack application credential secret to
  request a node launch.

Green Test:
- ADR 0003 and the research brief define a signed desired-state contract,
  deny-by-default policy, cleanup rules, audit shape, and the first live smoke
  scope.
- The first brokerless live smoke creates and deletes one private VM in
  `TRA230023` without a floating IP and without Central Hub access to user
  OpenStack credentials.

Steps:
- [x] Add brokerless user-agent ADR.
- [x] Add brokerless user-agent research brief.
- [x] Define desired-state JSON sketch.
- [x] Define agent-result JSON sketch.
- [x] Define denial rules for unsigned, expired, replayed, tampered, and
  project-mismatched requests.
- [x] Define the first brokerless live node-launch smoke scope.
- [x] Build brokerless agent smoke harness.
- [x] Add local unsigned-request denial test.
- [x] Add local tampered-request denial test.
- [x] Add local `no_floating_ip=false` denial test.
- [x] Run read-only OpenStack preflight in `TRA230023`.
- [x] Run live one-VM create/delete smoke in `TRA230023`.
- [x] Compare brokerless user-agent path against the central broker pai-sho
  path.

Validation/Evidence:
- Added `docs/decisions/0003-brokerless-user-agent-architecture.md`.
- Added `docs/brokerless-user-agent-research.md`.
- Added `scripts/brokerless-openstack-agent-smoke.py`.
- Added `docs/brokerless-openstack-agent-smoke.md`.
- This plan documents Freenet only as a candidate coordination substrate, not a
  required dependency for the first live smoke.
- First live brokerless smoke is intentionally limited to one private VM
  create/delete cycle before K3s, Kairos, JupyterHub, Outpost, or browser
  behavior.
- Static validation passed for ADR 0003, the research brief, and the updated
  implementation plan.
- `python3 scripts/brokerless-openstack-agent-smoke.py --local-denial-tests`
  passed. It denied unsigned, tampered, expired, replayed, project-mismatched,
  and `no_floating_ip=false` requests.
- `python3 scripts/brokerless-openstack-agent-smoke.py --preflight` passed for
  `TRA230023` with project ID `53f449a040d14cef8512b69e4ad521cd`, image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`, flavor `m3.small`, network
  `b1bca63f-e34b-47e5-bf96-565515f38326`, projected need `2` vCPU,
  `6144` MB RAM, and `1` port.
- Live brokerless one-node smoke passed with
  `OPENSTACK_SMOKE_CONFIRM=live-brokerless-agent-node` and pinned image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`.
- Live smoke created private server
  `a0c62245-63b4-4d30-91d3-463d011b1f9d` and private port
  `4306b286-c909-49ab-bfd0-2e8d6147f5c4`, verified ownership tags by
  read-back, attached no floating IP, deleted both resources, and read-back
  found no `js2-brokerless-agent-20260522141558` servers or ports.
- Changed-file secret-pattern scan returned no matches.
- GitLab work item #21 contains brokerless one-node smoke evidence note
  `3377263797`.
- Added `docs/remote-openstack-control-path-comparison.md`.
- Added `docs/decisions/0004-next-remote-openstack-control-path.md`.
- Decision 0004 chooses a brokerless user-agent daemon skeleton with local
  contract tests as the next slice. It keeps central broker plus pai-sho as the
  notebook-routing reference path.

### Part 6B: Brokerless User-Agent Daemon Skeleton

Goal: Turn the in-process brokerless smoke into a local daemon-shaped service
without live OpenStack mutation.

Status: complete

Red Test:
- The daemon accepts invalid signed desired state or requires real OpenStack
  credentials during local tests.

Green Test:
- Local tests prove the daemon validates signed desired state, persists redacted
  state, reports status, and reconciles fake resources without real OpenStack
  credentials.

Steps:
- [x] Add a brokerless agent module or script with a local HTTP server bound to
  `127.0.0.1`.
- [x] Add `POST /v1/desired-state` for signed desired-state envelopes.
- [x] Add `GET /v1/requests/{request_id}` for redacted request status.
- [x] Add `POST /v1/reconcile` for fake-adapter cleanup reconciliation.
- [x] Persist desired and observed state to a local JSON state file.
- [x] Use a fake OpenStack adapter in daemon tests.
- [x] Deny unsigned desired state.
- [x] Deny tampered desired state.
- [x] Deny expired desired state.
- [x] Deny replayed desired state.
- [x] Deny project-mismatched desired state.
- [x] Deny `no_floating_ip=false` desired state.
- [x] Verify daemon logs and status output do not contain credentials,
  signatures, private keys, Keystone tokens, kubeconfigs, tunnel tickets, or
  replayable signed envelopes.
- [x] Keep live OpenStack smoke in
  `scripts/brokerless-openstack-agent-smoke.py`; do not run live OpenStack from
  daemon tests.

Validation/Evidence:
- Added `scripts/brokerless-openstack-agent-daemon.py`.
- Added `docs/brokerless-openstack-agent-daemon.md`.
- `python3 -m py_compile scripts/brokerless-openstack-agent-daemon.py` passed.
- `python3 scripts/brokerless-openstack-agent-daemon.py --run-contract-tests`
  passed. The tests used temporary local state, a loopback HTTP server, and a
  fake OpenStack adapter only.
- Contract tests covered valid create/status, unsigned denial, tampered denial,
  expired denial, replay denial, project mismatch denial,
  `no_floating_ip=false` denial, redacted status, and fake cleanup
  reconciliation.
- Changed-file secret-pattern scan returned no matches.
- GitLab work item #21 contains control-path comparison and daemon evidence
  note `3377342538`.

### Part 6D: Freenet Tiny OpenStack Fixture Smoke

Goal: Install and start real Freenet on private-only tiny VMs in `CCR190024`
and `TRA230023`.

Status: complete

Red Test:
- Freenet install or service startup fails on private-only `m3.tiny` Ubuntu
  Minimal VMs.

Green Test:
- CCR and TRA private-only VMs print Freenet binary, version, service, and pass
  markers to console logs, and cleanup read-back finds no owned resources.

Steps:
- [x] Add a Freenet tiny OpenStack smoke harness.
- [x] Add an operator document for the Freenet tiny smoke.
- [x] Validate script syntax and shellcheck.
- [x] Run read-only OpenStack preflight in `CCR190024` and `TRA230023`.
- [x] Run live private-only Freenet install smoke in `CCR190024` and
  `TRA230023`.
- [x] Verify no floating IPs.
- [x] Verify Freenet version from console logs.
- [x] Verify Freenet service marker from console logs.
- [x] Verify cleanup read-back for servers, ports, and security groups.

Validation/Evidence:
- Added `scripts/remote-freenet-tiny-openstack-smoke.sh`.
- Added `docs/remote-freenet-tiny-openstack-smoke.md`.
- `bash -n scripts/remote-freenet-tiny-openstack-smoke.sh` passed.
- `shellcheck scripts/remote-freenet-tiny-openstack-smoke.sh` passed.
- `PREFLIGHT_ONLY=1 scripts/remote-freenet-tiny-openstack-smoke.sh` passed.
- Read-only preflight used image `a29b47ac-6a01-4506-8751-367f6360f2f0`,
  flavor `m3.tiny`, CCR network `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`, and
  TRA network `b1bca63f-e34b-47e5-bf96-565515f38326`.
- OpenStack emitted the known non-fatal `403` warning for flavor access metadata
  during `flavor show`; flavor facts and quota checks still completed.
- Live smoke passed with CCR server
  `9b57f21c-5427-45a1-b2e0-64009c71cb8a`, CCR port
  `cef8e2a0-401e-4d2f-9522-dea30a13208a`, TRA server
  `ee90f68b-2352-4290-898f-a12f1737b0a3`, and TRA port
  `6c2b354a-3dd1-4d31-b38b-0f6f3b87d486`.
- Both VMs printed `JS2_FREENET_ALPHA_NOTES_DOCUMENTED`,
  `JS2_FREENET_BIN=/home/ubuntu/.local/bin/freenet`,
  `JS2_FREENET_VERSION_OK`, `JS2_FREENET_SERVICE_OK`, and
  `JS2_FREENET_SMOKE_PASS`.
- Both VMs reported Freenet version `0.2.61 (cc209be8d069)` with build
  timestamp `2026-05-21T17:51:54Z`.
- Floating IPs were `none`.
- Cleanup read-back found no resources with prefixes
  `js2-freenet-tiny-20260522152539-ccr` or
  `js2-freenet-tiny-20260522152539-tra`.
- `codex-writing-style --file docs/remote-freenet-tiny-openstack-smoke.md`
  returned `warnings=0`.
- Changed-file secret-pattern scan returned no matches.
- `plan_doc.py validate` and `git diff --check` passed after the Freenet
  harness and doc update.
- GitLab work item #21 contains Freenet tiny evidence note `3377551120`.

### Part 6E: Freenet River Desired-State Transport Smoke

Goal: Exchange a desired-state message and a result message over River on
Freenet between private-only VMs in `CCR190024` and `TRA230023`.

Status: blocked

Red Test:
- River cannot carry a desired-state/result exchange between the two private-only
  VMs, or the test requires a floating IP.

Green Test:
- TRA sends desired-state JSON over River, CCR receives it, CCR sends result
  JSON over River, TRA receives it, both VMs print pass markers, no floating IPs
  exist, and cleanup read-back finds no owned resources.

Steps:
- [x] Add a Freenet River transport smoke harness.
- [x] Add an operator document for the Freenet River transport smoke.
- [x] Validate script syntax and shellcheck.
- [x] Run read-only OpenStack preflight in `CCR190024` and `TRA230023`.
- [x] Switch the Freenet River smoke default to a common 4-8 vCPU flavor.
- [ ] Run live private-only River desired-state/result smoke.
- [ ] Verify no floating IPs.
- [ ] Verify River room and invite bootstrap markers.
- [ ] Verify desired-state receipt on CCR.
- [ ] Verify result receipt on TRA.
- [ ] Verify cleanup read-back for servers, ports, and security groups.
- [ ] Use `iroh-ssh`, `pai-sho`, or fowl for no-FIP SSH debugging only if
  console evidence is not sufficient.

Validation/Evidence:
- Added `scripts/remote-freenet-river-transport-smoke.sh`.
- Added `docs/remote-freenet-river-transport-smoke.md`.
- `bash -n scripts/remote-freenet-river-transport-smoke.sh` passed.
- `shellcheck scripts/remote-freenet-river-transport-smoke.sh` passed.
- `PREFLIGHT_ONLY=1 scripts/remote-freenet-river-transport-smoke.sh` passed.
- Read-only preflight used image `a29b47ac-6a01-4506-8751-367f6360f2f0`,
  flavor `m3.tiny`, CCR network `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`, and
  TRA network `b1bca63f-e34b-47e5-bf96-565515f38326`.
- OpenStack emitted the known non-fatal `403` warning for flavor access metadata
  during `flavor show`; flavor facts and quota checks still completed.
- First live attempt failed on CCR before River room creation because Ubuntu
  24.04 apt Cargo `1.75.0` cannot build `riverctl v0.1.62`, which depends on a
  crate that requires Rust 2024 edition support.
- Failed attempt created CCR server
  `e2488f24-cd26-4c3d-bea1-1cfc0d8f26d6` and CCR port
  `0e9ed3b9-452f-4677-864f-2322d90b2163`; cleanup removed the server, port,
  and security group. TRA resources were not created.
- The harness now installs current stable Rust with `rustup` before
  `cargo install riverctl`.
- The harness now filters its own script path out of the Freenet process check
  before deciding whether to use the system service fallback.
- Second live attempt failed before River install because Freenet user-service
  restart returned permission denied, and `freenet service install --system`
  refused direct root execution. The harness now starts `freenet network` with
  `nohup` as user `ubuntu` before trying the system-service path.
- Third live attempt installed and started the Freenet system service, but the
  harness process check raced service readiness and failed before River install.
  The harness now waits for either `systemctl is-active freenet` or a Freenet
  process before failing.
- Fourth live attempt installed Freenet `0.2.61`, Rust `1.95.0`, and
  `riverctl 0.1.62` on private-only `m3.tiny`, but `riverctl debug websocket`
  failed with `Connection refused`. The harness now dumps Freenet systemd,
  journal, listening-port, and state-log diagnostics on failure.
- Fifth diagnostic attempt showed `freenet.service` restart loops with
  `Permission denied` in `/home/ubuntu/.local/state/freenet/freenet.error.log`.
  The harness now restores `ubuntu:ubuntu` ownership for Freenet and Rust state
  paths before each Freenet start path.
- Sixth attempt was interrupted to stop using `m3.tiny`. It created CCR server
  `f637018f-ea99-405d-a797-15c574d53f03` and CCR port
  `64cfc5e2-e5c9-4ae8-87e4-d28308504538`; cleanup read-back found zero matching
  CCR/TRA servers, ports, and security groups.
- Flavor discovery found common 4-8 vCPU options in both projects:
  `m3.quad` with 4 vCPU and `m3.medium` with 8 vCPU. The harness now defaults
  to `m3.medium`.
- Read-only `m3.medium` preflight passed in both projects. Each project reported
  8 vCPU, 30720 MB RAM, and 60 GB disk for `m3.medium`.
- Seventh live attempt used `m3.medium` in both projects. CCR created the River
  room and disposable invite. TRA installed Freenet and built `riverctl` in
  `44.50s`, then failed before desired-state send. Cleanup read-back found zero
  matching CCR/TRA servers, ports, and security groups.
- The harness now retries TRA invite acceptance to allow Freenet/River contract
  propagation, and it prints exact River failure context before long diagnostic
  tails.
- Eighth live attempt proved the local River WebSocket path works on TRA, then
  failed at invite acceptance after 60 retries. Freenet logs showed repeated
  `GET relay: all peers exhausted`, `NotFound`, and `RING_TRANSPORT_DESYNC`.
- The harness now asks CCR to `riverctl room republish` after invite creation
  and every minute while it waits for the desired-state message.
- Ninth live attempt used CCR room republish. It still failed at TRA invite
  acceptance after 60 retries. Evidence showed `JS2_RIVER_WEBSOCKET_OK`,
  repeated `JS2_RIVER_ROOM_REPUBLISH_OK`, repeated `NotFound`, and repeated
  `RING_TRANSPORT_DESYNC`.
- Result: larger instances, bounded invite retry, and room republish do not make
  Freenet/River a working desired-state transport between these two private JS2
  projects today.

### Part 6F: Freenet fdev Website Contract Smoke

Goal: Prove a lighter Freenet path than River by publishing a static website
contract from `CCR190024` and retrieving it from `TRA230023`.

Status: active

Red Test:
- A private-only TRA VM cannot get or HTTP-fetch a website contract published
  from a private-only CCR VM without River.

Green Test:
- CCR publishes a static website with prebuilt `fdev`, TRA gets the contract
  state, TRA fetches the website through the local Freenet HTTP route, both VMs
  print pass markers, no floating IPs exist, and cleanup read-back finds no
  owned resources.

Steps:
- [x] Inspect Freenet and `fdev` release CLI paths.
- [x] Add a Freenet `fdev website` OpenStack smoke harness.
- [x] Add an operator document for the Freenet `fdev website` smoke.
- [x] Validate script syntax and shellcheck.
- [x] Run read-only OpenStack preflight in `CCR190024` and `TRA230023`.
- [x] Run live private-only Freenet `fdev website` publish/get smoke.
- [x] Verify no floating IPs.
- [x] Verify CCR publish marker.
- [ ] Verify TRA `fdev execute get` marker.
- [ ] Verify TRA Freenet HTTP website marker.
- [x] Verify cleanup read-back for servers, ports, and security groups.

Validation/Evidence:
- Downloaded and inspected the `fdev` crate and release asset.
- `fdev` release asset
  https://github.com/freenet/freenet-core/releases/download/v0.2.61/fdev-x86_64-unknown-linux-musl.tar.gz
  contains a direct `fdev` binary.
- The release binary reports `Freenet Development Tool 0.3.224`.
- `fdev website publish --help` confirms a built-in website publish path.
- `fdev execute get --help` confirms the contract-state read path.
- Added `scripts/remote-freenet-fdev-website-smoke.sh`.
- Added `docs/remote-freenet-fdev-website-smoke.md`.
- `bash -n scripts/remote-freenet-fdev-website-smoke.sh` passed.
- `shellcheck scripts/remote-freenet-fdev-website-smoke.sh` passed.
- `plan_doc.py validate` passed.
- `git diff --check` passed.
- `codex-writing-style --file docs/remote-freenet-fdev-website-smoke.md`
  returned `warnings=0`.
- `PREFLIGHT_ONLY=1 scripts/remote-freenet-fdev-website-smoke.sh` passed.
- Read-only preflight used image `a29b47ac-6a01-4506-8751-367f6360f2f0`,
  flavor `m3.quad`, CCR network `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`,
  and TRA network `b1bca63f-e34b-47e5-bf96-565515f38326`.
- Each project reported 4 vCPU, 15360 MB RAM, and 20 GB disk for `m3.quad`.
- OpenStack emitted the known non-fatal `403` warning for flavor access
  metadata during `flavor show`; flavor facts and quota checks still completed.
- Live smoke created CCR server `771240be-f749-49e6-8026-e37aff102fb7`,
  CCR port `cc0538ce-a011-4b32-8b3b-24413af0a1fd`, TRA server
  `00f44047-3ba2-4864-909d-549c483b6d18`, and TRA port
  `2b97b71f-5d83-4317-a281-b5eace5723a2`.
- Both VMs had no floating IPs.
- CCR installed Freenet `0.2.61`, installed `fdev` `0.3.224`, reached
  `JS2_FDEV_QUERY_OK`, and published website contract
  `9dYmLvEyuKP3vGHbk4kUtc5nxvcpDU4NPvUJT7Ju92hC` with
  `JS2_FREENET_WEBSITE_PUBLISH_STATUS=0`.
- TRA installed Freenet `0.2.61`, installed `fdev` `0.3.224`, reached
  `JS2_FDEV_QUERY_OK`, then failed all 24 `fdev execute get` attempts with
  `Contract not found: 9dYmLvEyuKP3vGHbk4kUtc5nxvcpDU4NPvUJT7Ju92hC`.
- TRA Freenet logs showed repeated `GET relay: all peers exhausted`, repeated
  `RING_TRANSPORT_DESYNC`, zero ring connections, and failed outbound
  handshakes.
- Result: a lighter `fdev website` path avoids River and Rust builds, but it
  still does not provide working CCR-to-TRA contract propagation on private-only
  JS2 VMs today.
- Cleanup read-back found zero matching CCR/TRA servers, ports, and security
  groups for prefix `js2-freenet-fdev-web-20260523010135`.

### Part 6G: TRA230023 Fixed K3s Backend And CephFS Gate

Goal: Convert the work item #21 outline into the narrowed v1 backend: one fixed
`TRA230023` K3s cluster with static CephFS home directories.

Status: active

Red Test:
- A remote notebook can start on an undersized flavor, without CephFS CSI, or
  with a fresh non-persistent home directory.

Green Test:
- Remote spawning is disabled until `TRA230023` K3s uses an allowed flavor,
  has enough image storage, has a Bound static CephFS PVC, persists
  `/home/jovyan` after restart, and isolates two users through
  `subPath: {safe_username}`.

Steps:
- [x] Record the operator decision to use `TRA230023` for all v1 remote spawns.
- [x] Record that allocation membership checks are out of scope for v1.
- [x] Update ADR 0004 so brokerless daemon work is no longer the next v1 slice.
- [x] Update the OpenStack K3s smoke default flavor to `m3.medium`.
- [x] Add a smoke-script flavor floor of `2` vCPU and `8192` MiB RAM.
- [x] Add a remote K3s node image-storage check for `>=200 GiB`.
- [x] Add a remote CephFS CSI presence check.
- [x] Add a static home PV/PVC Bound check.
- [x] Add a `/home/jovyan` persistence-after-restart check.
- [x] Add a two-user isolation check.
- [x] Add a no-dynamic-user-PVC check.
- [ ] Keep max active remote notebooks at `2` for the first live pilot.
- [x] Update GitLab work item #21 with this extension to the existing outline.

Validation/Evidence:
- `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh` passed after the
  boot-volume, storage, and CephFS-required home checks were added.
- The smoke now creates the VM from a `220 GiB` delete-on-termination boot
  volume and preflights volume-count plus volume-gigabyte quota.
- The smoke now fails if remote K3s image storage under
  `/var/lib/rancher/k3s` is below `200 GiB`.
- `REQUIRE_CEPHFS_HOME=1` now requires `cephfs.csi.ceph.com`, a Bound static
  home PVC, no extra PVCs in the home namespace, `/home/jovyan` persistence
  after restart, and two-user isolation.
- Read-only `TRA230023` inventory on 2026-06-02 found current image
  `9fd63017-112e-4b6c-8b9e-238892895199`, network
  `b1bca63f-e34b-47e5-bf96-565515f38326`, `m3.medium` as `8` vCPU and
  `30720` MiB RAM, `m3.quad` as `4` vCPU and `15360` MiB RAM, and enough
  volume quota for one `220 GiB` boot volume.
- `PREFLIGHT_ONLY=1 OPENSTACK_SOURCE_CIDR=127.0.0.1/32 ... scripts/remote-outpost-openstack-k3s-smoke.sh`
  passed against `TRA230023`; output ended with `OpenStack K3s smoke preflight
  PASSED`. Nova still emits the known non-fatal flavor-access `403`.
- GitLab work item #21 contains follow-up note `3408992864` with commit,
  preflight, and cap follow-up evidence.

### Part 6H: TRA230023 Manila Home Share And Existing Backend Smoke

Goal: Create the dedicated `TRA230023` CephFS home share and make the smoke
harness work against a pre-existing remote K3s backend.

Status: active

Red Test:
- A fixed remote backend can mount no home PVC, or a user gets a fresh home
  after restart.

Green Test:
- The fixed remote backend has a Bound static CephFS home PVC, can reach at
  least one Ceph monitor, and passes the CephFS-required remote Outpost smoke.

Steps:
- [x] Create Manila share `tra230023-jhub-user-homes` in `TRA230023`.
- [x] Size the share at `1000Gi`.
- [x] Create active CephX RW access rule.
- [x] Add SOPS-encrypted CephX Secret for the remote backend.
- [x] Add remote CephFS CSI values, PV, and PVC manifests.
- [x] Add existing remote K3s mode to the OpenStack K3s smoke.
- [x] Add Ceph monitor reachability gate to the smoke.
- [x] Apply CephFS CSI, Secret, PV, and PVC to the fixed remote K3s backend.
- [x] Run the CephFS-required smoke against the fixed remote K3s backend.
- [x] Add self-provisioning ownership for fresh CephFS home subPaths.

Validation/Evidence:
- `TRA230023` Manila quota before create showed `gigabytes in_use=0 limit=1000`
  and `shares in_use=0 limit=50`.
- Manila share `tra230023-jhub-user-homes` was created with UUID
  `42b8c1e9-2da1-48d0-b036-72c191ecea33`, size `1000Gi`, status
  `available`, and share type `cephfsnativetype`.
- CephX access rule `c14a1fbf-9b81-49bc-a2fd-a743cb90a6d9` is `active` with
  RW access.
- The SOPS-encrypted
  `projects/community/storage/ceph/remote-tra230023/ceph-home-rw-secret.yaml`
  tracks secret material.
- MR !102 applied the CephFS CSI, Secret, PV, and PVC to fixed backend
  `tra230023-jhub-backend-01`.
- The fixed backend smoke passed with `REQUIRE_CEPHFS_HOME=1` against
  `149.165.174.55`; it verified remote-only single-user Pods, image
  `quay.io/jupyter/minimal-notebook:python-3.13.12`, CephFS persistence after
  restart, and two-user isolation.
- Follow-up validation found fresh CephFS `subPath` directories came up as
  `root:root` mode `755`; the smoke now uses a KubeSpawner init container to
  set `/home/jovyan` ownership to `1000:100` mode `700` before notebook start.
- Fresh-user validation passed with `SMOKE_USER=remote-init-202606020714-a`
  and `SMOKE_OTHER_USER=remote-init-202606020714-b`; postcheck verified both
  CephFS subPaths persisted as `1000:100 700`.

### Part 7: Outpost Deployment

Goal: Start the remote JupyterHub single-user Pod through a durable Outpost and KubeSpawner.

Status: active

Red Test:
- Outpost denies a direct unauthenticated request.
- Outpost rejects an unapproved `custom_misc.image` override before remote Pod creation.

Green Test:
- One CPU notebook Pod starts through the durable `TRA230023` Outpost.

Steps:
- [x] Add durable Outpost Helm values for the fixed `TRA230023` remote backend.
- [x] Add SOPS-managed Outpost crypt key, Basic Auth users, and SSH private key material.
- [x] Configure Outpost to accept image overrides only from trusted `jupyterhub` identity.
- [x] Configure the active remote notebook cap at `2` through Outpost flavors.
- [x] Configure KubeSpawner in the remote cluster.
- [x] Keep static CephFS home storage with `subPath: {safe_username}`.
- [x] Extend the smoke harness to test a durable existing Outpost release.
- [x] Deploy JupyterHub Outpost into the remote cluster.
- [x] Start one CPU notebook Pod through the durable Outpost.
- [x] Verify the notebook Pod environment does not receive OpenStack credentials, EdgeVPN token, kubeconfig, broker token, or Outpost service key references.
- [x] Verify the notebook Pod spec does not reference forbidden control-plane env, Secret, ConfigMap, or mount names.
- [x] Verify the notebook container does not receive a Kubernetes service-account token mount.
- [x] Verify disallowed image override reaches a terminal failed spawn and creates no remote Pod.

Validation/Evidence:
- `projects/community/outpost/remote-tra230023/values.yaml` pins the durable Outpost release inputs and allowed image set.
- `scripts/remote-outpost-openstack-k3s-smoke.sh` now supports `USE_EXISTING_OUTPOST=1`, `EXPECT_SPAWN_FAILURE=1`, terminal denied-spawn evidence, and Pod spec/runtime control-plane reference checks.
- Durable Outpost Helm release `tra230023-jupyterhub-outpost` deployed in `outpost` and reached revision `2`.
- Initial durable smoke correctly failed with Outpost HTTP `419` because `allow_override` denied OutpostSpawner-managed routing keys; the allowlist now includes those routing keys while still restricting image override values.
- Durable minimal-notebook smoke passed with users `remote-durable-202606020841-a` and `remote-durable-202606020841-b`.
- Durable DevOps smoke passed with users `remote-durable-devops-202606020845-a` and `remote-durable-devops-202606020845-b`.
- Durable Marimo smoke passed with users `remote-durable-marimo-202606020849-a` and `remote-durable-marimo-202606020849-b`.
- Durable denial probe passed with `EXPECT_SPAWN_FAILURE=1` and denied image `quay.io/jupyter/base-notebook:latest`; follow-up hardening now requires terminal failure evidence and no remote Pod before passing.
- Postcheck verified all six successful durable-smoke CephFS home directories as `1000:100 700`.
- Cleanup verified no local Kind clusters and remote `outpost` retained only durable Outpost services/pod plus PVC `tra230023-jhub-user-homes`.
- Follow-up hardening changed the README smoke commands to decrypt the Outpost SSH key with `mktemp` and remove it with a shell `trap`.
- Follow-up minimal-notebook smoke passed with `SMOKE_USER=remote-harden-202606020928-a` and `SMOKE_OTHER_USER=remote-harden-202606020928-b`; it exercised the new Pod spec and service-account-token checks.
- Follow-up denial probe passed with `SMOKE_USER=remote-deny-harden-202606020931`, `EXPECT_SPAWN_FAILURE=1`, and denied image `quay.io/jupyter/base-notebook:latest`; it exercised terminal failure evidence and no remote Pod creation.
- Cleanup read-back after follow-up smokes found no local Kind clusters and no `/tmp/tra230023-outpost-smoke-id_ed25519.*` key files.
- Durable Outpost still exposes API and SSH as NodePorts; Part 8 must record OpenStack security-group evidence or move to a private path before central Hub integration.

### Part 8: Central Hub Integration

Goal: Let a test Hub user launch a fixed `TRA230023` remote CPU profile.

Status: pending

Red Test:
- Stale or invalid project selection fails before spawn.

Green Test:
- The user reaches the remote notebook through the Central Hub URL.

Steps:
- [ ] Verify OpenStack security groups restrict durable Outpost NodePorts `30081` and `30022` to the approved central Hub source or private path.
- [ ] Add a test-only OutpostSpawner profile to the Community Hub.
- [ ] Do not show a v1 `project_id` selector.
- [ ] Set backend to fixed `TRA230023`.
- [ ] Add spawn-form field for `profile`.
- [ ] Add spawn-form field for `lifetime_hours`.
- [ ] Query the broker for `TRA230023` capacity options.
- [ ] Pass fixed project `TRA230023`, backend, and profile to broker.
- [ ] Create the Hub proxy route only after Outpost reports a ready notebook service.
- [ ] Show actionable spawn failure messages without secret data.

Validation/Evidence:
- Pending.

### Part 8A: Project-Hosted Outpost Backlog

Goal: Record the future architecture where projects host reusable Outposts for
the Community Hub, their own Hub frontends, or another trusted Hub client.

Status: active

Red Test:
- The plan still describes `TRA230023` as the only long-term remote backend.

Green Test:
- Work item #21 and this plan describe project-hosted Outposts, multiple Hub
  frontend clients, and non-Jetstream2 Kubernetes Outposts as future work.

Steps:
- [x] Record that Outpost is a reusable compute-plane endpoint.
- [x] Record that each host project controls its own Outpost capacity and
  storage.
- [x] Record that the Community Hub uses a least-privilege Outpost client
  credential instead of cloud-admin credentials.
- [x] Record that project-owned Hub frontends can use the same Outpost with
  separate credentials.
- [x] Record that commercial-cloud Kubernetes clusters can host compatible
  Outposts.
- [ ] Define an Outpost registry keyed by backend or project.
- [ ] Define the minimum Outpost contract for non-Jetstream2 clusters.
- [ ] Define home-directory isolation for multiple Hub frontends on one
  Outpost.
- [ ] Pilot `CCR190024` as the first second-project Outpost after `TRA230023`.

Validation/Evidence:
- GitLab work item #21 note `3423287411` read-back verified.

### Part 9: Cleanup And Reconciliation

Goal: Delete every broker-owned resource and recover from interrupted operations.

Status: pending

Red Test:
- Broker crash during spawn leaves resources untagged.

Green Test:
- Reconciler deletes all expired tagged resources.

Steps:
- [ ] Tag every managed OpenStack resource with `managed-by=js2-central-hub-broker`.
- [ ] Tag every managed OpenStack resource with `session-id`.
- [ ] Tag every managed OpenStack resource with `project-id`.
- [ ] Tag every managed OpenStack resource with `hub-user-hash`.
- [ ] Tag every managed OpenStack resource with `ttl-expiry`.
- [ ] Delete notebook Pods on stop.
- [ ] Delete per-session namespaces on stop.
- [ ] Delete Outpost resources on stop when the cluster is session-scoped.
- [ ] Delete controller and worker VMs on stop for the spike.
- [ ] Delete owned ports on stop.
- [ ] Delete owned floating IPs on stop.
- [ ] Delete owned volumes on stop.
- [ ] Delete owned secrets on stop.
- [ ] Run reconciler every `5m`.
- [ ] Scan tagged resources in OpenStack.
- [ ] Mark resources `orphaned` when broker state and OpenStack reality diverge.
- [ ] Clean expired resources automatically when policy allows.
- [ ] Clean orphaned resources automatically when policy allows.

Validation/Evidence:
- Pending.

### Part 10: Observability And Audit

Goal: Make every session explainable without exposing secrets.

Status: pending

Red Test:
- Synthetic token string in logs fails validation.

Green Test:
- One session lifecycle can be reconstructed from audit logs without secrets.

Steps:
- [ ] Emit audit event for authorization decision.
- [ ] Emit audit event for project selection.
- [ ] Emit audit event for preflight result.
- [ ] Emit audit event for VM create.
- [ ] Emit audit event for bootstrap phase changes.
- [ ] Emit audit event for Outpost readiness.
- [ ] Emit audit event for notebook spawn.
- [ ] Emit audit event for user stop.
- [ ] Emit audit event for TTL cleanup.
- [ ] Emit audit event for failure and orphan cleanup.
- [ ] Add metric for phase latency.
- [ ] Add metric for failure count by phase.
- [ ] Add metric for active sessions per project.
- [ ] Add metric for quota denies.
- [ ] Add metric for orphan count.
- [ ] Add metric for cleanup duration.
- [ ] Add log scan that fails if synthetic secret values appear in logs.

Validation/Evidence:
- Pending.

### Part 11: Documentation And Runbook

Goal: Give operators repeatable procedures before pilot use.

Status: pending

Red Test:
- Runbook lacks forced cleanup command.

Green Test:
- Operator can follow runbook in staging without extra decisions.

Steps:
- [ ] Add architecture diagram.
- [ ] Add operator runbook for enabling one project.
- [ ] Add operator runbook for rotating project credentials.
- [ ] Add operator runbook for inspecting a failed session.
- [ ] Add operator runbook for forced cleanup of one session.
- [ ] Add operator runbook for revoking one user.
- [ ] Add operator runbook for disabling one project.
- [ ] Add operator runbook for disabling all remote spawning.
- [ ] Add user-facing limitations for prototype status.
- [ ] Add user-facing limitations for TTL behavior.
- [ ] Add user-facing limitations for data persistence.
- [ ] Add user-facing limitations for CPU-only scope.

Validation/Evidence:
- Pending.

## Step Log

- 2026-05-21T02:04:43Z | Created initial local implementation plan and threat model from GitLab issue #21 scope. | status=active | evidence=local plan file
- 2026-05-21T02:07:27Z | Validated the plan frontmatter, required sections, whitespace, and secret-marker hygiene. | status=active | evidence=`plan_doc.py validate`; `git diff --check`; required-section `rg`; secret-marker `rg`
- 2026-05-21T02:11:25Z | Opened MR !95, requested reviewer `julianpistorius`, and updated GitLab issue #21 with Part 1 evidence. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95; issue note `3370534200`
- 2026-05-21T02:34:01Z | Added the two-Kind Outpost smoke slice and operator document. | status=active | evidence=`scripts/remote-outpost-kind-smoke.sh`; `docs/remote-outpost-kind-smoke.md`
- 2026-05-21T02:35:13Z | Validated the two-Kind smoke harness syntax and plan schema. | status=active | evidence=`bash -n scripts/remote-outpost-kind-smoke.sh`; `plan_doc.py validate`; `git diff --check`
- 2026-05-21T02:36:45Z | First two-Kind smoke attempt hit Docker Hub auth on the default Kind node image, so the harness now defaults Kind and Outpost pulls to `mirror.gcr.io`. | status=active | evidence=`kindest/node:v1.35.0` Docker Hub pull failed with PAT-required auth; `docker manifest inspect mirror.gcr.io/kindest/node:v1.35.0` and `mirror.gcr.io/jupyterjsc/jupyterhub-outpost:2.1.1` passed
- 2026-05-21T02:48:49Z | Second two-Kind smoke attempt reached Outpost and failed because no flavor was sent, so the harness now sends Outpost flavor `minimal`. | status=active | evidence=Hub log: `Start with flavor None not allowed. Allowed values for user: ['default', 'minimal']`
- 2026-05-21T02:58:37Z | Third two-Kind smoke attempt created the remote notebook Pod. Hub-side SSH service creation failed because the sync Kubernetes client sent API requests as `system:anonymous`. The harness now pins `kubernetes==30.1.0`. | status=active | evidence=remote Pod `jupyter-remote-kind-user` Running; `kubernetes==36.0.0` `auth_settings()` was `{}`; `kubernetes==30.1.0` read `service/hub` with the Hub service-account token
- 2026-05-21T03:05:23Z | Fourth two-Kind smoke attempt spawned the remote notebook and built the SSH route, but unnamed-server poll/stop used `/services//...`; the harness now uses named server `remote`. | status=active | evidence=Hub log: `User remote-kind-user took 3.470 seconds to start`; remote Pod remained after stop because Outpost returned `405` for `/services//`
- 2026-05-21T03:09:09Z | Two-Kind Outpost smoke passed end to end. | status=active | evidence=`RECREATE_CLUSTERS=1 KEEP_CLUSTERS=1 scripts/remote-outpost-kind-smoke.sh`; remote Pod `jupyter-remote-kind-user--remote`; remote image `quay.io/jupyter/minimal-notebook:python-3.13.12`
- 2026-05-21T03:10:51Z | Deleted the temporary Kind clusters after collecting smoke evidence. | status=active | evidence=`kind delete cluster --name js2-central-hub-kind`; `kind delete cluster --name js2-remote-user-kind`
- 2026-05-21T03:11:43Z | Re-ran static validation and secret-pattern scans after the passing smoke. | status=active | evidence=`bash -n`; `plan_doc.py validate`; `git diff --check`; writing-style warn-only checks; secret-pattern `rg`; `kind get clusters`
- 2026-05-21T03:18:57Z | Updated GitLab issue #21 with Part 1A evidence and verified the remote issue and MR text by API read-back. | status=complete | evidence=issue note `3370647282`; MR !95 description contains smoke validation and LLM disclosure
- 2026-05-21T05:19:32Z | Added the one-VM OpenStack K3s Outpost smoke slice with fail-closed live mutation gates and default cleanup. | status=active | evidence=`scripts/remote-outpost-openstack-k3s-smoke.sh`; `docs/remote-outpost-openstack-k3s-smoke.md`
- 2026-05-21T05:21:09Z | Validated the OpenStack K3s smoke harness syntax, operator doc style, plan schema, whitespace, secret scan, and read-only OpenStack preflight. | status=active | evidence=`bash -n`; `writing-style warnings=0`; `plan_doc.py validate`; `git diff --check`; secret-pattern `rg`; `PREFLIGHT_ONLY=1 scripts/remote-outpost-openstack-k3s-smoke.sh`
- 2026-05-21T05:28:17Z | Ran the live one-VM OpenStack K3s Outpost smoke and verified default cleanup. | status=complete | evidence=`OpenStack K3s smoke PASSED`; server `js2-outpost-smoke-20260521052224`; remote Pod `jupyter-remote-openstack-user--remote`; cleanup read-back returned empty OpenStack smoke resource lists and no Kind clusters
- 2026-05-21T05:31:55Z | Updated GitLab issue #21 and MR !95 with Part 1B evidence and verified both by read-back. | status=complete | evidence=issue note `3370858972`; MR !95 description contains OpenStack K3s smoke validation and LLM disclosure
- 2026-05-21T16:52:26Z | Added the two-project no-FIP Kairos, K3s, and EdgeVPN smoke harness for `CCR190024` and `TRA230023`. | status=active | evidence=`scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh`; `bash -n`; read-only preflight passed
- 2026-05-21T16:52:26Z | Added the no-FIP Kairos smoke operator document with usage, safety gates, and current blocker. | status=active | evidence=`docs/remote-kairos-edgevpn-jupyterhub-smoke.md`
- 2026-05-21T16:52:26Z | Proved attached-volume Kairos installation from Ubuntu Minimal after binding host udev state into the installer container. | status=active | evidence=direct root install failed on mounted `/dev/sda`; attached-volume install reached `JS2_KAIROS_VOLUME_INSTALL_DONE`
- 2026-05-21T16:52:26Z | Proved blank Cinder Kairos boot volumes need UEFI/Q35 image metadata before final server boot. | status=active | evidence=volume metadata absent before patch; final Kairos console booted after setting `hw_firmware_type=uefi`, `hw_machine_type=q35`, `hw_disk_bus=scsi`, and `hw_scsi_model=virtio-scsi`
- 2026-05-21T16:52:26Z | Diagnosed current blocker: Kairos boots and SSH works on the private network, but K3s stays inactive because EdgeVPN has no assigned node IP. | status=blocked | evidence=private helper showed SSH open, `edgevpn@kairos.service` active, `k3s.service` inactive, and provider log `node doesn't have an ip yet`
- 2026-05-21T16:52:26Z | Verified cleanup after failed no-FIP Kairos/EdgeVPN runs. | status=active | evidence=empty OpenStack server, volume, keypair, security group lists; empty Docker smoke container list; no leftover local smoke keys
- 2026-05-21T17:48:10Z | Switched the Kairos smoke to direct single-node K3s plus a manual static-address EdgeVPN systemd service. | status=active | evidence=`scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh`; `bash -n`; `git diff --check`
- 2026-05-21T17:48:10Z | Proved both no-FIP Kairos VMs start K3s and the manual EdgeVPN service. | status=blocked | evidence=CCR private diagnostic `K3S_ACTIVE=active`, `EDGEVPN_ACTIVE=active`; TRA private diagnostic `K3S_ACTIVE=active`, `EDGEVPN_ACTIVE=active`
- 2026-05-21T17:48:10Z | Diagnosed the remaining blocker as cross-project EdgeVPN reachability, not Kairos or K3s bootstrap. | status=blocked | evidence=local EdgeVPN API listed only operator `10.245.0.10`; CCR and TRA EdgeVPN logs announced only private OpenStack addresses
- 2026-05-22T05:43:11Z | Added the no-FIP Kairos, K3s, and Iroh/pai-sho smoke harness for `CCR190024` and `TRA230023`. | status=active | evidence=`scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`
- 2026-05-22T05:43:11Z | Added the Iroh/pai-sho smoke operator document with staged preflight, K3s, and browser-notebook runs. | status=active | evidence=`docs/remote-kairos-pai-sho-jupyterhub-smoke.md`
- 2026-05-22T05:43:11Z | Fixed the JupyterHub browser smoke `kubectl port-forward` command to bind with `--address 127.0.0.1` and use `${HUB_LOCAL_PORT}:80` as the port spec. | status=active | evidence=`scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`
- 2026-05-22T05:45:20Z | Validated the Iroh/pai-sho harness syntax, plan schema, whitespace, operator-doc style, and read-only OpenStack preflight. | status=active | evidence=`bash -n`; `plan_doc.py validate`; `git diff --check`; `codex-writing-style --file docs/remote-kairos-pai-sho-jupyterhub-smoke.md`; `PREFLIGHT_ONLY=1 scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`
- 2026-05-22T06:10:12Z | Ran the first TRA-only live Iroh/pai-sho smoke. Kairos install and final VM boot completed, but ticket and kubeconfig markers did not appear in the final Kairos console before timeout. | status=active | evidence=`OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho TARGET_PROJECTS=tra RUN_JUPYTERHUB_SMOKE=0 PAI_SHO_TIMEOUT_SECONDS=900 scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`
- 2026-05-22T06:10:12Z | Verified cleanup after the failed TRA-only Iroh/pai-sho smoke. | status=active | evidence=empty `TRA230023` server, volume, keypair, and security group read-back for `js2-kairos-pai-sho-20260522054600`
- 2026-05-22T06:10:12Z | Added a private-only artifact helper VM for Iroh/pai-sho ticket, kubeconfig, and service diagnostic collection over the private tenant network. | status=active | evidence=`scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh`; read-only preflight now checks `4` cores and `12288` MB RAM per selected project
- 2026-05-22T06:31:01Z | Ran the second TRA-only live Iroh/pai-sho smoke. The artifact helper booted, but private IP parsing passed a JSON `addresses` value to SSH. | status=active | evidence=helper console repeated `hostname contains invalid characters`
- 2026-05-22T06:31:01Z | Verified cleanup after the second failed TRA-only Iroh/pai-sho smoke. | status=active | evidence=empty `TRA230023` server, volume, keypair, and security group read-back for `js2-kairos-pai-sho-20260522061108`
- 2026-05-22T06:31:01Z | Fixed OpenStack private IP extraction for both structured and string `addresses` shapes. | status=active | evidence=`server_fixed_ip`; sample `jq` checks returned `10.1.2.3`, `10.1.2.4`, and `10.1.2.5`
- 2026-06-02T11:33:00Z | Added a test-only Community Hub `TRA230023 CPU Pilot` profile backed by the durable TRA230023 Outpost. | status=active | evidence=Hub release `community-jhub-test` revision `47`; Outpost release `tra230023-jupyterhub-outpost` revision `3`; remote e2e passed for `community-e2e-r13`; local CPU regression passed for `community-e2e-local4`
- 2026-05-22T06:38:04Z | Passed the TRA-only live Iroh/pai-sho K3s smoke with no floating IPs. | status=active | evidence=`Kairos pai-sho K3s smoke PASSED`; server `js2-kairos-pai-sho-20260522063135-tra`; `Floating IPs: none`
- 2026-05-22T06:38:04Z | Verified cleanup after the passing TRA-only Iroh/pai-sho smoke. | status=active | evidence=empty `TRA230023` server, volume, keypair, and security group read-back for `js2-kairos-pai-sho-20260522063135`
- 2026-05-22T06:48:17Z | Passed the two-project live Iroh/pai-sho K3s smoke with no floating IPs. | status=active | evidence=`Kairos pai-sho K3s smoke PASSED`; CCR server `js2-kairos-pai-sho-20260522063900-ccr`; TRA server `js2-kairos-pai-sho-20260522063900-tra`; `Floating IPs: none`
- 2026-05-22T06:48:17Z | Verified cleanup after the passing two-project Iroh/pai-sho smoke. | status=active | evidence=empty `CCR190024` and `TRA230023` server, volume, keypair, and security group read-back for `js2-kairos-pai-sho-20260522063900`
- 2026-05-22T06:57:36Z | Ran the first full TRA browser Iroh/pai-sho smoke. JupyterHub deployed and spawned the notebook Pod, but the manual kernel WebSocket upgrade returned `HTTP/1.1 403 Forbidden`. | status=active | evidence=Helm chart `4.3.5`; JupyterHub `5.4.6`; `pod/jupyter-remote-pai-sho-user--remote condition met`; `websocket upgrade failed`
- 2026-05-22T06:57:36Z | Verified cleanup after the failed TRA browser Iroh/pai-sho smoke. | status=active | evidence=empty `TRA230023` server, volume, keypair, and security group read-back for `js2-kairos-pai-sho-20260522064905`
- 2026-05-22T06:57:36Z | Fixed the WebSocket browser probe to send matching origin, token authorization, and authenticated session cookies. | status=active | evidence=embedded Python compile check passed
- 2026-05-22T07:06:15Z | Passed the full TRA browser Iroh/pai-sho smoke with no floating IPs. | status=active | evidence=`browser-path and kernel websocket checks passed`; `Kairos pai-sho JupyterHub smoke PASSED`; TRA server `js2-kairos-pai-sho-20260522065834-tra`; user Pod `jupyter-remote-pai-sho-user--remote`
- 2026-05-22T07:06:15Z | Verified cleanup after the passing full TRA browser Iroh/pai-sho smoke. | status=active | evidence=empty `TRA230023` server, volume, keypair, and security group read-back for `js2-kairos-pai-sho-20260522065834`
- 2026-05-22T07:07:42Z | Ran final local validation after the passing live browser smoke. | status=active | evidence=`bash -n`; embedded Python compile check; `shellcheck`; `plan_doc.py validate`; `git diff --check`; `codex-writing-style`; changed-file secret scan
- 2026-05-22T13:11:40Z | Added ADR 0002 for the Central Hub remote OpenStack no-FIP introduction path. | status=active | evidence=`docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`
- 2026-05-22T13:11:40Z | Chose Iroh/pai-sho for the next broker prototype and kept production approval blocked on threat review and broker-owned controls. | status=active | evidence=ADR 0002; Part 6 checklist updated
- 2026-05-22T13:14:16Z | Validated ADR 0002 and the updated implementation plan. | status=active | evidence=`plan_doc.py validate`; `git diff --check`; `codex-writing-style --file docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`; changed-file secret scan
- 2026-05-22T13:46:39Z | Added ADR 0003 for the brokerless user-agent architecture track. | status=active | evidence=`docs/decisions/0003-brokerless-user-agent-architecture.md`
- 2026-05-22T13:46:39Z | Added the brokerless user-agent research brief with desired-state, result, threat delta, audit, and first-live-smoke scope. | status=active | evidence=`docs/brokerless-user-agent-research.md`
- 2026-05-22T13:49:35Z | Validated ADR 0003, the brokerless research brief, and the updated implementation plan. | status=active | evidence=`plan_doc.py validate`; `git diff --check`; `codex-writing-style`; changed-file secret scan
- 2026-05-22T14:13:08Z | Added the brokerless OpenStack user-agent smoke harness and operator document. | status=active | evidence=`scripts/brokerless-openstack-agent-smoke.py`; `docs/brokerless-openstack-agent-smoke.md`
- 2026-05-22T14:13:08Z | Passed local brokerless denial tests for unsigned, tampered, expired, replayed, project-mismatched, and `no_floating_ip=false` desired state. | status=active | evidence=`python3 scripts/brokerless-openstack-agent-smoke.py --local-denial-tests`
- 2026-05-22T14:13:08Z | Passed read-only brokerless OpenStack preflight in `TRA230023`. | status=active | evidence=image `a29b47ac-6a01-4506-8751-367f6360f2f0`; flavor `m3.small`; network `b1bca63f-e34b-47e5-bf96-565515f38326`; projected need `2` vCPU, `6144` MB RAM, `1` port
- 2026-05-22T14:13:08Z | Passed live brokerless one-node create/delete smoke in `TRA230023` with no floating IP. | status=active | evidence=server `efe26e22-e4c7-46d8-a9db-d81b4323201c`; port `100a4ec7-b636-48a6-bb8d-982bade845f6`; cleanup read-back empty for `js2-brokerless-agent-20260522141201`
- 2026-05-22T14:14:14Z | Validated brokerless smoke docs, implementation plan, whitespace, and changed-file secret hygiene. | status=active | evidence=`plan_doc.py validate`; `git diff --check`; `codex-writing-style`; changed-file secret scan
- 2026-05-22T14:17:02Z | Re-ran the live brokerless one-node smoke after adding explicit OpenStack tag read-back checks. | status=active | evidence=server `a0c62245-63b4-4d30-91d3-463d011b1f9d`; port `4306b286-c909-49ab-bfd0-2e8d6147f5c4`; cleanup read-back empty for `js2-brokerless-agent-20260522141558`
- 2026-05-22T14:20:40Z | Updated GitLab work item #21 and MR !95 with brokerless one-node smoke evidence and verified both by read-back. | status=active | evidence=issue note `3377263797`; MR !95 SHA `4df30e75e5d3a66a13a0e7572ce2b952d497496d`
- 2026-05-22T14:30:29Z | Compared the brokerless user-agent path against the central broker plus pai-sho path. | status=active | evidence=`docs/remote-openstack-control-path-comparison.md`
- 2026-05-22T14:30:29Z | Added Decision 0004 and chose a brokerless user-agent daemon skeleton with local contract tests as the next slice. | status=active | evidence=`docs/decisions/0004-next-remote-openstack-control-path.md`
- 2026-05-22T14:32:14Z | Validated the control-path comparison, Decision 0004, implementation plan, whitespace, and changed-file secret hygiene. | status=active | evidence=`plan_doc.py validate`; `git diff --check`; `codex-writing-style`; changed-file secret scan
- 2026-05-22T14:35:52Z | Added the brokerless user-agent daemon skeleton and local operator document. | status=active | evidence=`scripts/brokerless-openstack-agent-daemon.py`; `docs/brokerless-openstack-agent-daemon.md`
- 2026-05-22T14:35:52Z | Passed daemon skeleton contract tests with a loopback HTTP server, local JSON state, and fake OpenStack adapter. | status=complete | evidence=`python3 scripts/brokerless-openstack-agent-daemon.py --run-contract-tests`
- 2026-05-22T14:37:26Z | Validated the daemon skeleton, daemon docs, implementation plan, whitespace, and changed-file secret hygiene. | status=complete | evidence=`python3 -m py_compile`; `plan_doc.py validate`; `git diff --check`; `codex-writing-style`; changed-file secret scan
- 2026-05-22T14:40:24Z | Updated GitLab work item #21 and MR !95 with control-path comparison, ADR 0004, and daemon skeleton evidence. | status=complete | evidence=issue note `3377342538`; MR !95 SHA `47d4279fa77907b5cc6441370dd5d4490ca71b23`
- 2026-05-22T15:29:25Z | Added the Freenet tiny OpenStack fixture smoke harness and operator document. | status=active | evidence=`scripts/remote-freenet-tiny-openstack-smoke.sh`; `docs/remote-freenet-tiny-openstack-smoke.md`
- 2026-05-22T15:29:25Z | Passed read-only Freenet tiny OpenStack preflight in `CCR190024` and `TRA230023`. | status=active | evidence=image `a29b47ac-6a01-4506-8751-367f6360f2f0`; flavor `m3.tiny`; CCR network `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`; TRA network `b1bca63f-e34b-47e5-bf96-565515f38326`
- 2026-05-22T15:29:25Z | Passed live private-only Freenet install smoke in `CCR190024` and `TRA230023` with no floating IPs. | status=complete | evidence=CCR server `9b57f21c-5427-45a1-b2e0-64009c71cb8a`; CCR port `cef8e2a0-401e-4d2f-9522-dea30a13208a`; TRA server `ee90f68b-2352-4290-898f-a12f1737b0a3`; TRA port `6c2b354a-3dd1-4d31-b38b-0f6f3b87d486`; Freenet `0.2.61 (cc209be8d069)`; cleanup read-back empty for `js2-freenet-tiny-20260522152539`
- 2026-05-22T15:33:16Z | Validated the Freenet tiny harness, operator document, implementation plan, whitespace, and changed-file secret hygiene. | status=complete | evidence=`bash -n`; `shellcheck`; `plan_doc.py validate`; `git diff --check`; `codex-writing-style`; changed-file secret scan
- 2026-05-22T15:38:29Z | Updated GitLab work item #21 and MR !95 with Freenet tiny smoke evidence. | status=complete | evidence=issue note `3377551120`; MR !95 read-back verified; reviewer `julianpistorius`; LLM disclosure present
- 2026-05-22T15:52:53Z | Added the Freenet River transport smoke harness and operator document. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`; `docs/remote-freenet-river-transport-smoke.md`; `bash -n`; `shellcheck`
- 2026-05-22T15:54:10Z | Passed read-only Freenet River transport OpenStack preflight in `CCR190024` and `TRA230023`. | status=active | evidence=image `a29b47ac-6a01-4506-8751-367f6360f2f0`; flavor `m3.tiny`; CCR network `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`; TRA network `b1bca63f-e34b-47e5-bf96-565515f38326`
- 2026-05-22T16:02:44Z | Ran the first live Freenet River transport attempt. It failed before River room creation because apt Cargo `1.75.0` cannot build current `riverctl`; cleanup read-back found no CCR server, port, or security group, and TRA resources were not created. | status=active | evidence=CCR server `e2488f24-cd26-4c3d-bea1-1cfc0d8f26d6`; CCR port `0e9ed3b9-452f-4677-864f-2322d90b2163`; `feature edition2024 is required`; `ccr_sg_missing`; `tra_sg_missing`
- 2026-05-22T16:02:44Z | Patched the Freenet River transport harness to install stable Rust with `rustup` and to avoid false Freenet process detection from the harness script path. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`; `bash -n`; `shellcheck`
- 2026-05-22T16:08:27Z | Ran the second live Freenet River transport attempt. It failed before River install because Freenet user-service restart returned permission denied and system-service install refused direct root execution; cleanup read-back found no CCR server, port, or security group, and TRA resources were not created. | status=active | evidence=CCR server `8f1c29b6-baab-4163-b24f-4a09f2c5e3c7`; CCR port `c651d473-ff4f-4b92-b586-92ca991d32e7`; `freenet_process_not_running`; `ccr_sg_missing`; `tra_sg_missing`
- 2026-05-22T16:08:27Z | Patched the Freenet River transport harness to start `freenet network` with `nohup` as user `ubuntu` before trying the system-service fallback. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`
- 2026-05-22T16:16:00Z | Ran the third live Freenet River transport attempt. It installed and started the Freenet system service, but the harness raced service readiness and failed before River install; cleanup read-back found no CCR server, port, or security group, and TRA resources were not created. | status=active | evidence=CCR server `548865e2-a97e-49e4-b0d4-6527f51f21fe`; CCR port `0b9d50bb-d285-4ee4-b07f-325bbfadf77d`; `Started freenet.service`; `freenet_process_not_running`; `ccr_sg_missing`; `tra_sg_missing`
- 2026-05-22T16:16:00Z | Patched the Freenet River transport harness to wait for either `systemctl is-active freenet` or a Freenet process before failing. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`; `bash -n`; `shellcheck`
- 2026-05-22T16:45:31Z | Ran the fourth live Freenet River transport attempt. It installed Freenet `0.2.61`, Rust `1.95.0`, Cargo `1.95.0`, and `riverctl 0.1.62`, but River could not connect to the local Freenet WebSocket; cleanup removed CCR resources, and TRA resources were not created. | status=active | evidence=CCR server `b2ac8fb9-d212-41c5-965b-cfb4c7357d2d`; CCR port `a7142e30-ffc8-4b91-a317-0df7803f76eb`; `river 0.1.62`; `Failed to connect to WebSocket: IO error: Connection refused`; `ccr_sg_missing`; `tra_sg_missing`
- 2026-05-22T16:45:31Z | Patched the Freenet River transport harness to emit Freenet systemd, journal, listening-port, and state-log diagnostics on failure. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`
- 2026-05-22T17:03:37Z | Ran the Freenet River diagnostic attempt with a shorter websocket wait. It showed `freenet.service` restart loops and `Permission denied` in Freenet state logs; cleanup read-back found no CCR server, port, or security group, and TRA resources were not created. | status=active | evidence=CCR server `80e647b1-d7fb-4a83-888b-11bbadbfa4e9`; CCR port `827075f5-5b18-46c0-b339-b1f178274ff0`; `freenet.service: Main process exited`; `freenet.error.log`; `Permission denied`; `ccr_sg_missing`; `tra_sg_missing`
- 2026-05-22T17:03:37Z | Patched the Freenet River transport harness to restore `ubuntu:ubuntu` ownership for Freenet and Rust state paths before Freenet start attempts. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`
- 2026-05-22T17:13:00Z | Stopped the in-flight `m3.tiny` Freenet River retry and verified cleanup before changing flavor size. | status=active | evidence=CCR server `f637018f-ea99-405d-a797-15c574d53f03`; CCR port `64cfc5e2-e5c9-4ae8-87e4-d28308504538`; CCR/TRA servers `0`; CCR/TRA ports `0`; CCR/TRA security groups `0`
- 2026-05-22T17:14:56Z | Switched the Freenet River smoke default from `m3.tiny` to common 8-vCPU flavor `m3.medium`; `m3.quad` is the common 4-vCPU fallback. | status=active | evidence=CCR and TRA flavor lists include `m3.quad` with 4 vCPU and `m3.medium` with 8 vCPU
- 2026-05-22T17:18:00Z | Passed `m3.medium` read-only preflight in `CCR190024` and `TRA230023`. | status=active | evidence=flavor `m3.medium`; 8 vCPU; 30720 MB RAM; 60 GB disk; known non-fatal flavor-access `403`
- 2026-05-22T17:28:00Z | Ran `m3.medium` live Freenet River transport attempt. CCR reached River room and invite readiness, TRA built `riverctl` in `44.50s`, then failed before desired-state send; cleanup read-back found zero owned CCR/TRA servers, ports, and security groups. | status=active | evidence=CCR server `b89cd26b-0a96-4547-9235-105159be6ef0`; CCR port `341fb69f-8d61-4a5c-9435-a3e825c6c5e5`; TRA server `e175a7f2-2291-404e-8c73-5034d4233718`; TRA port `6054c046-6943-4b37-9bbc-404559f1d8d8`; `JS2_RIVER_INVITE_READY`; `Finished release profile [optimized] target(s) in 44.50s`; cleanup read-back `0`
- 2026-05-22T17:30:00Z | Patched the Freenet River transport harness to retry TRA invite acceptance and print exact failure context before long diagnostic tails. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`; `bash -n`; `shellcheck`
- 2026-05-22T17:52:07Z | Ran the invite-accept retry attempt. TRA reached `JS2_RIVER_WEBSOCKET_OK`, then failed after 60 invite-accept retries; cleanup read-back found zero owned CCR/TRA servers, ports, and security groups. | status=active | evidence=CCR server `86785c7a-182a-4196-9cb3-8c2d2cf3fd5a`; CCR port `ddccc7af-3c54-4a54-95d4-a638d36261d4`; TRA server `e54ac9a4-c162-4ba1-a306-028d0c1697bc`; TRA port `eb4342b4-31b9-415a-a9f9-d24965fe70b5`; `invite_accept_failed`; `GET relay: all peers exhausted`; `NotFound`; `RING_TRANSPORT_DESYNC`; cleanup read-back `0`
- 2026-05-22T17:52:07Z | Patched the Freenet River transport harness to republish the CCR room after invite creation and during the desired-state wait. | status=active | evidence=`scripts/remote-freenet-river-transport-smoke.sh`; `bash -n`; `shellcheck`
- 2026-05-22T18:14:06Z | Ran the republish-enabled Freenet River transport attempt. CCR repeatedly reported `JS2_RIVER_ROOM_REPUBLISH_OK`, but TRA still failed after 60 invite-accept retries; cleanup read-back found zero owned CCR/TRA servers, ports, and security groups. | status=blocked | evidence=CCR server `a07715b7-1ee4-4940-ac2b-0588003af64b`; CCR port `585c566a-fca2-426f-a29c-bc6be0ea3201`; TRA server `c22c2fb7-5196-44d9-bbb9-6f051a406a7a`; TRA port `19013d0c-efc4-4e97-98d9-4cb0ff99a51e`; `JS2_RIVER_WEBSOCKET_OK`; `JS2_RIVER_ROOM_REPUBLISH_OK`; `invite_accept_failed`; `NotFound`; `RING_TRANSPORT_DESYNC`; cleanup read-back `0`
- 2026-05-23T00:49:06Z | Added the Freenet `fdev website` smoke to test contract publish/get without River or a Rust build. | status=active | evidence=`scripts/remote-freenet-fdev-website-smoke.sh`; `docs/remote-freenet-fdev-website-smoke.md`; `fdev` release binary reports `Freenet Development Tool 0.3.224`
- 2026-05-23T00:58:38Z | Validated the Freenet `fdev website` smoke harness, operator document, implementation plan, and whitespace. | status=active | evidence=`bash -n`; `shellcheck`; `plan_doc.py validate`; `git diff --check`; `codex-writing-style --file docs/remote-freenet-fdev-website-smoke.md`
- 2026-05-23T01:00:44Z | Passed read-only Freenet `fdev website` OpenStack preflight in `CCR190024` and `TRA230023`. | status=active | evidence=image `a29b47ac-6a01-4506-8751-367f6360f2f0`; flavor `m3.quad`; CCR network `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`; TRA network `b1bca63f-e34b-47e5-bf96-565515f38326`
- 2026-05-23T01:18:08Z | Ran the live Freenet `fdev website` smoke. CCR published the website contract, but TRA could not retrieve it after 24 attempts; cleanup read-back found zero owned CCR/TRA servers, ports, and security groups. | status=blocked | evidence=contract `9dYmLvEyuKP3vGHbk4kUtc5nxvcpDU4NPvUJT7Ju92hC`; `Contract not found`; `GET relay: all peers exhausted`; `RING_TRANSPORT_DESYNC`; cleanup read-back `0`

- 2026-06-02T02:18:00Z | Integrated the operator `TRA230023` v1 decision into the existing work item #21 outline and canonical plan. | status=active | evidence=ADR 0004 superseded; K3s smoke default `m3.medium`; flavor floor `2` vCPU and `8192` MiB RAM; CephFS home gate added; allocation membership checks deferred for v1; `plan_doc.py validate` valid true; `git diff --check`; `bash -n`

- 2026-06-02T03:57:57Z | Added the fixed TRA230023 K3s smoke storage and CephFS-required home gates. | status=active | evidence=220 GiB boot volume; >=200 GiB K3s image-storage check; CephFS CSI check; Bound static PVC check; no dynamic PVC check; home persistence restart check; two-user isolation check; bash -n

- 2026-06-02T03:59:00Z | Passed read-only TRA230023 OpenStack preflight for the updated K3s smoke. | status=active | evidence=image `9fd63017-112e-4b6c-8b9e-238892895199`; flavor `m3.medium`; boot volume `220GiB`; network `b1bca63f-e34b-47e5-bf96-565515f38326`; known non-fatal flavor-access `403`

- 2026-06-02T04:03:49Z | Updated MR !95 and work item #21 after the TRA storage-gate commit and verified read-back plus commit statuses. | status=complete | evidence=MR !95 SHA `bbb6a4654c762487d574ded2cd1879531cc4a90b`; reviewer `julianpistorius`; work item note `3408992864`; statuses `image_source_validation`, `community_hostname_hook_validation`, `cue_validation`, `secret_detection` success

- 2026-06-02T04:45:09Z | Created the dedicated TRA230023 Manila home share and added remote storage manifests plus existing-backend smoke mode. | status=active | evidence=share `42b8c1e9-2da1-48d0-b036-72c191ecea33`; access rule `c14a1fbf-9b81-49bc-a2fd-a743cb90a6d9`; size `1000Gi`; SOPS Secret; `bash -n`

- 2026-06-02T07:14:27Z | Added the fresh CephFS home ownership follow-up after fixed-backend validation. | status=active | evidence=MR !102 note `3409267245`; work item #21 note `3409267232`; clean `subPath` dirs observed as `root:root 755`; target fix is KubeSpawner init container ownership `1000:100 700`

- 2026-06-02T07:24:12Z | Passed the fresh-user TRA230023 CephFS ownership smoke. | status=complete | evidence=`OpenStack K3s smoke PASSED`; fresh users `remote-init-202606020714-a` and `remote-init-202606020714-b`; postcheck `1000:100 700`; no Kind clusters; `outpost` retained only PVC `tra230023-jhub-user-homes`

- 2026-06-02T08:58:00Z | Deployed durable `TRA230023` Outpost and passed minimal, DevOps, Marimo, and disallowed-image durable smokes. | status=complete | evidence=Helm release `tra230023-jupyterhub-outpost` revision `2`; `OpenStack K3s smoke PASSED`; denied image `quay.io/jupyter/base-notebook:latest`; CephFS postcheck `1000:100 700`; no local Kind clusters

- 2026-06-04T17:25:50Z | Added project-hosted Outposts to the backlog model. | status=active | evidence=Community Hub can use a least-privilege Outpost client credential; project-owned Hub frontends can use the same Outpost with separate credentials; non-Jetstream2 Kubernetes clusters can host compatible Outposts; `CCR190024` remains the first second-project pilot after `TRA230023`; GitLab work item #21 note `3423287411` read-back verified

## Validation

Required local checks for this plan:

```bash
python3 /home/exouser/.agents/skills/implementation-plan/scripts/plan_doc.py validate docs/central-hub-remote-openstack-implementation-plan.md
git diff --check
rg -n "gitlab_issue|## Summary|## Problem|## Success Criteria|## Out Of Scope|## Constraints|## Parts|## Step Log|## Validation|## Risks|## Publish Targets|## Handoff" docs/central-hub-remote-openstack-implementation-plan.md
```

Expected results:

- `plan_doc.py validate` passes.
- `git diff --check` returns no whitespace errors.
- Required-section `rg` finds all required sections.
- Secret-pattern scan returns no matches for credential secret env vars, static
  token values, static password values, private key markers, or raw kubeconfig
  payload markers.

Required GitLab checks after issue update:

```bash
glab issue view 21 -R jetstream-cloud/jetstream2/eot/hubs/config --output json
glab api 'projects/jetstream-cloud%2Fjetstream2%2Feot%2Fhubs%2Fconfig/issues/21/notes?per_page=20&sort=asc'
```

## Risks

| Risk | Owner | Mitigation | Validation | Kill Criterion |
|---|---|---|---|---|
| Identity confusion | Hub auth owner | Use stable identity claim and record mapping from Hub user to Keystone user/project | Auth tests cover changed display name, email, and username cases | Hub identity cannot be mapped to a stable Keystone identity |
| Cross-project spawn | Broker owner | Verify authorization before any OpenStack mutation and bind session to one project ID | Unauthorized project selection test creates no OpenStack resources | Any unauthorized project mutation |
| OpenStack credential leakage | Broker owner | Store credentials only in broker-managed secret storage and never mount them into notebooks | Notebook secret scan and log scan pass | Any OpenStack credential appears in notebook, logs, metrics, issue text, or browser output |
| EdgeVPN token leakage | Broker owner | Generate per-cluster token and keep it out of notebook namespace | Notebook env, files, Secret mounts, and logs do not contain token | Any EdgeVPN token appears outside broker/bootstrap scope |
| Kubeconfig or Outpost key leakage | Outpost owner | Use service-specific credentials and namespace isolation | Notebook cannot access kubeconfig, Outpost key, or broker admin token | User notebook can read remote cluster admin material |
| Tunnel exposure | Network owner | Route notebook only through Central Hub path and fail closed on tunnel errors | Public ingress scan finds no broad notebook endpoint | Tunnel requires broad inbound access to user project |
| Quota exhaustion | Broker owner | Run preflight quota checks and enforce per-project/session limits | Insufficient quota test creates no resources | Broker creates resources beyond configured quota budget |
| Orphaned billable resources | Cleanup owner | Tag all resources and run reconciler every `5m` | Broker crash test leaves tagged resources and reconciler removes them | Reconciler cannot remove leaked billable resources |
| Cleanup failure | Cleanup owner | Make delete operations idempotent and read back remote state after mutation | Partial failure test resumes cleanup after restart | Manual cleanup is required for normal failed spawn |
| Bootstrap reliability | Backend owner | Keep CPU-only spike and compare Kairos-on-Ubuntu with direct K3s/EdgeVPN fallback | Ten spawn/stop cycles complete with at least `95%` success | Repeatability test success is below `95%` |
| Operator complexity | Operator owner | Add runbook and end-to-end walkthrough before pilot | Operator follows staging runbook without extra decisions | Operator cannot explain resource ownership and cleanup path |
| Brokerless agent compromise | Brokerless agent owner | Keep credentials local to the user-side agent, require signed desired state, deny by default, and redact all credential material | Local denial tests pass and live smoke output contains no credential markers | Agent cannot protect app credentials from notebook, Hub, logs, or status output |
| Brokerless cleanup loss | Brokerless agent owner | Add TTL cleanup and read-back reconciliation in the agent before adding JupyterHub behavior | One-VM smoke deletes all tagged resources after normal stop and after injected failure | User-side agent cannot reliably delete owned billable resources |

## Publish Targets

- Canonical local plan: `docs/central-hub-remote-openstack-implementation-plan.md`.
- GitLab issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95.

## Handoff

Continue in the dedicated worktree:

```bash
cd /home/exouser/dev/js2/hubs/worktrees/config-central-hub-remote-openstack-plan
```

Before live OpenStack mutation:

- review this threat model;
- update GitLab issue #21 with review evidence;
- confirm sacrificial OpenStack project;
- pin the featured Ubuntu Minimal image UUID;
- get explicit operator approval for the first live mutation.
