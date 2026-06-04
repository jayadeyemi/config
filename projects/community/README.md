# Jetstream2 DataHub & Workbench Values

This directory contains the initial JupyterHub values scaffold for the
Jetstream2 DataHub & Workbench. JupyterHub is the implementation substrate;
the user-facing service name is `Jetstream2 DataHub & Workbench`.

The ACCESS-backed `hub-test` path is GitOps-managed after the matching GitOps
MR is merged. Direct Helm remains the emergency override path. OAuth and runtime
secret values come from encrypted overlays. Non-secret auth policy and admin
users come from normal values.

## Helm Chart

- chart: `jupyterhub/jupyterhub`
- version: `4.3.4`
- app version: `5.4.5`

## Values Files

- `values/base.yaml`: shared CPU-only hub baseline
- `values/test.yaml`: `hub-test.jetstream-cloud.org`
- `values/test-helm-smoke.yaml`: temporary Dummy-auth HTTP smoke overlay
- `values/test-helm-tls-smoke.yaml`: Helm-only DNS/TLS smoke overlay for `hub-test`
- `values/test-static-homes.yaml`: Helm-only static CephFS/Manila home overlay
- `values/test-access.yaml`: unencrypted ACCESS/CILogon test access policy and admin users
- `values/ceph-csi-cephfs.yaml`: Helm-only CephFS CSI driver values
- `values/prod.yaml`: `hub.jetstream-cloud.org`
- `values/prod-helm-bootstrap.yaml`: direct-Helm HTTP bootstrap overlay for
  initial production LoadBalancer allocation
- `values/prod-static-homes.yaml`: static CephFS/Manila home overlay for prod
- `values/prod-access.yaml`: unencrypted ACCESS/CILogon prod allow/admin users
- `values/registry-cache.yaml`: temporary in-cluster registry-cache values
- `values/monitoring.yaml`: `kube-prometheus-stack` values for cluster monitoring
- `build/`: direct-applied `hub-test` image-building registry and BinderHub manifests
- `secrets/binderhub-hub-service-token.values.sops.yaml`: encrypted Helm values
  overlay for the `binder` JupyterHub service token
- `secrets/test-access.sops.yaml`: encrypted ACCESS/CILogon test OAuth and
  runtime values; test access policy and admin users live in `values/test-access.yaml`
- `secrets/prod-access.sops.yaml`: encrypted ACCESS/CILogon prod OAuth and
  runtime values; allow/admin users live in `values/prod-access.yaml`
- `secrets/binderhub-hub-service-token-prod.values.sops.yaml`: encrypted Helm
  values overlay for the prod `binder` JupyterHub service token
- `secrets/community-hub.kubeconfig.sops.yaml`: encrypted Magnum kubeconfig for
  the live `community-hub` cluster
- `storage/hub-test-hub-db-pv.yaml`: static Cinder PV for `hub-test` Hub DB
- `storage/ceph/`: CephFS/Manila shared-home docs and templates

Use the encrypted kubeconfig for live Community Hub operations:

```bash
tmpdir="$(mktemp -d)"
trap "rm -rf \"$tmpdir\"" EXIT
sops -d projects/community/secrets/community-hub.kubeconfig.sops.yaml > "$tmpdir/community-hub.kubeconfig"
chmod 600 "$tmpdir/community-hub.kubeconfig"
KUBECONFIG="$tmpdir/community-hub.kubeconfig" kubectl get ns jhub-test jhub-prod
```

Render examples:

```bash
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
sops -d projects/community/secrets/test.sops.yaml > "$tmpdir/test-secret.yaml"
sops -d projects/community/secrets/binderhub-hub-service-token.values.sops.yaml > "$tmpdir/binder-service-token.yaml"
helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --values "$tmpdir/binder-service-token.yaml"

sops -d projects/community/secrets/test-access.sops.yaml > "$tmpdir/test-access-secret.yaml"

helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-static-homes.yaml \
  --values projects/community/values/test-access.yaml \
  --values "$tmpdir/binder-service-token.yaml" \
  --values "$tmpdir/test-access-secret.yaml"

kubectl apply -f projects/community/storage/hub-test-hub-db-pv.yaml

helm upgrade --install community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --create-namespace \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --values "$tmpdir/binder-service-token.yaml" \
  --wait \
  --timeout 10m

helm upgrade community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --values "$tmpdir/binder-service-token.yaml" \
  --wait \
  --timeout 10m

helm template community-ceph-csi-cephfs ceph-csi/ceph-csi-cephfs \
  --version 3.16.2 \
  --namespace ceph-csi-cephfs \
  --values projects/community/values/ceph-csi-cephfs.yaml

helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values projects/community/values/test-static-homes.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --values "$tmpdir/binder-service-token.yaml"

sops -d projects/community/secrets/prod-access.sops.yaml > "$tmpdir/prod-access-secret.yaml"
sops -d projects/community/secrets/binderhub-hub-service-token-prod.values.sops.yaml > "$tmpdir/binder-service-token-prod.yaml"

helm template community-jhub-prod jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-prod \
  --values projects/community/values/base.yaml \
  --values projects/community/values/prod.yaml \
  --values projects/community/values/prod-helm-bootstrap.yaml \
  --values projects/community/values/prod-static-homes.yaml \
  --values projects/community/values/prod-access.yaml \
  --values "$tmpdir/binder-service-token-prod.yaml" \
  --values "$tmpdir/prod-access-secret.yaml"

helm template community-registry-cache \
  projects/community/charts/registry-cache \
  --namespace registry-cache \
  --values projects/community/values/registry-cache.yaml

sops -d projects/community/secrets/monitoring.sops.yaml > /tmp/community-monitoring-secret.yaml
helm template community-monitoring prometheus-community/kube-prometheus-stack \
  --version 84.3.0 \
  --namespace monitoring \
  --include-crds \
  --values projects/community/values/monitoring.yaml \
  --values /tmp/community-monitoring-secret.yaml
```

## GitOps And Manual Override

`community-jhub-test` is owned by the Argo CD `Application` of the same name
in the GitOps repo. It deploys from config `main` into namespace `jhub-test`
with the same ACCESS-backed value stack used above.

The `Application` has automated sync with `prune: true` and no `selfHeal`.
Manual Helm changes can hold while the config revision is unchanged. A later
commit to config `main` can reconcile `hub-test` back to Git.

Use this direct Helm command only for an urgent override:

```bash
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
sops -d projects/community/secrets/test-access.sops.yaml > "$tmpdir/test-access-secret.yaml"
sops -d projects/community/secrets/binderhub-hub-service-token.values.sops.yaml > "$tmpdir/binder-service-token.yaml"
helm upgrade --install community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --create-namespace \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-static-homes.yaml \
  --values projects/community/values/test-access.yaml \
  --values "$tmpdir/binder-service-token.yaml" \
  --values "$tmpdir/test-access-secret.yaml" \
  --wait \
  --timeout 10m
```

If the override should persist, commit the same values change to config `main`
before another config change lands. If the override is temporary, let the next
config `main` commit reconcile it.

## Historical Helm Smoke

The first `hub-test` smoke used direct Helm before the ACCESS-backed GitOps
path. The smoke overlay uses:

- Dummy auth with one admin and allowed test user.
- `proxy.https.enabled=false` for LoadBalancer-IP HTTP smoke.
- `singleuser.storage.type: none`, so user pods do not create PVCs.
- `hub.db.type: sqlite-pvc` with `storageClassName: ""`, so the Hub DB PVC
  must bind to a static PV.
- encrypted smoke secrets in `projects/community/secrets/test.sops.yaml`.
- smoke-only anonymous XSRF source-IP CIDR handling, because Octavia and
  kube-proxy can present different private source IPs between anonymous
  `GET /hub/login` and `POST /hub/login`.

Do not run or repeat the live Helm install until these checks pass:

- the refreshed Magnum kubeconfig can reach `/readyz`;
- Cinder volume `community-hub-test-hub-db` exists;
- a static PV with the real Cinder volume UUID is applied;
- rendered manifests pass `scripts/validate_image_sources.py`;
- rendered manifests contain only the Hub DB PVC.

Historical smoke evidence:

- Helm release `community-jhub-test` is deployed in namespace `jhub-test`.
- Service `proxy-public` has LoadBalancer IP `149.165.172.255`.
- PVC `jhub-test/hub-db-dir` is Bound to PV `community-hub-test-hub-db`.
- The Cinder volume UUID is `0745700d-0f04-4d08-9a44-e27705f6d816`.
- Dummy-auth login as `admin` works through the public LoadBalancer.
- The CPU profile spawned pod `jupyter-admin` on node group `user-cpu`.
- `hub-test.jetstream-cloud.org` resolves to `149.165.172.255`.
- HTTPS login works through https://hub-test.jetstream-cloud.org/user/admin/lab.

## DNS And TLS Smoke

Use `values/test-helm-tls-smoke.yaml` only after the HTTP LoadBalancer smoke
is healthy. Apply it after `values/test-helm-smoke.yaml` so the final overlay
re-enables JupyterHub chart autohttps.

Current DNS targets:

- user-facing host: `hub-test.jetstream-cloud.org`
- CNAME target: `hub-test.ancillary.projects.jetstream-cloud.org`
- desired A record target: `149.165.172.255`
- Designate zone: `ancillary.projects.jetstream-cloud.org.`
- Designate recordset: `hub-test.ancillary.projects.jetstream-cloud.org.`

Current live TLS evidence:

- Helm release `community-jhub-test` runs at revision `6`.
- `autohttps` is Running in namespace `jhub-test`.
- `proxy-public` exposes `443` and `80` on LoadBalancer IP `149.165.172.255`.
- Public HTTPS works without `curl -k`.
- Dummy-auth login as `admin` reaches `/user/admin/lab` through HTTPS.

Validation:

- `dig +short hub-test.jetstream-cloud.org CNAME` returns the CNAME target.
- `dig +short hub-test.jetstream-cloud.org A` returns `149.165.172.255`.
- `curl -I https://hub-test.jetstream-cloud.org/hub/login` succeeds without
  `-k`.

## Curated Profiles

Production includes curated image-backed profiles in `values/prod.yaml`.
`hub-test` currently shows only the two AI-Unlocked tutorial profiles in
`values/test.yaml`, and both launch through the fixed `TRA230023` remote
Outpost backend.

The `hub-test` tutorial cards are:

- `AI-Unlocked Tutorial: JupyterLab + OpenCode`: JupyterLab, OpenCode,
  OpenStack CLI, and AI-Unlocked tutorial tools.
- `AI-Unlocked Tutorial: marimo Notebook`: reactive marimo notebooks,
  app-style notebook flows, Jetstream2 LLM inference, and `marimo-pair`.

| Profile | Latest tag or hub-test remote image | Prod image | Pod label |
| --- | --- | --- | --- |
| `OpenCode Environment` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode:latest` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode@sha256:d4d70dac0ed073219ad4d4d3e8a04fb83e3d23d8328a4bbcaf7ba25e530d3cfc` | `community-profile=opencode` |
| `DevOps Environment` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops:latest` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops@sha256:849869d7a83138ff30434b6d3ecd29e3bdaa9dbe8b913307d42763f817c23a58` | `community-profile=opencode-devops` |
| `AI-Unlocked Tutorial: JupyterLab + OpenCode` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26@sha256:912e4f340a353746472fb989ddc3bf1ae3d19f03e2d38495a853891bfaf9f423` | n/a | `community-profile=ai-unlocked-tutorial-jupyterlab` |
| `AI-Unlocked Tutorial: marimo Notebook` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo@sha256:cb1f69f12bff654b392b416fea3340efa46f50e2f11c6b4f172ad401c34047ba` | n/a | `community-profile=ai-unlocked-tutorial-marimo` |
| `AI-Unlocked 26 Environment` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26:latest` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26@sha256:2315d045fbd54b41e9a560fa93ad76b4a5977a463755281477a89450bf06c1cf` | `community-profile=ai-unlocked-26` |
| `Marimo Environment` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo:latest` | `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo@sha256:433c451f8f0587539f65909042f7921ad84af50f6e9983a5e1927b48f6ed1349` | `community-profile=marimo` |

The `hub-test` tutorial profiles use digest-pinned remote images because the
Outpost allow-list is security-sensitive. Production curated profiles also stay
digest-pinned.

## Profile Image Automation

The `check_community_profile_images` CI job detects curated profile image
changes and opens or updates one config MR for all stale production digests.

Run it from a scheduled or manual pipeline on `main` with
`CHECK_COMMUNITY_PROFILE_IMAGES=true`. Write mode requires the protected CI
variable `HUBS_AUTOMATION_TOKEN` with API access to the config project and read
access to the image registries.

The job reads `automation/community-profile-images.toml`, resolves each managed
image `latest` tag to a digest, compares it with the production pin in
`values/prod.yaml`, and updates the README image table in the batch MR.

The OpenCode-derived profiles use:

- Default URL: `/lab/workspaces/opencode`
- Starter repository: none. These profiles do not use `nbgitpuller`.

The Marimo profile uses:

- Default URL: `/marimo/`
- Starter repository: none. Use `nbgitpuller` for task-specific repositories.
- Marimo config: Jetstream2 LLM inference providers in
  `~/.config/marimo/marimo.toml`
- Agent Skill: `marimo-pair` in the user home for Codex, OpenCode, and
  Claude Code
- Server shutdown: `/hub/shutdown-server/` with `servers!user` token scope

Each curated profile uses:

- Scheduling: `user-cpu` node group
- Resources: `1` guaranteed CPU, `2` CPU limit, `4G` guaranteed memory, `8G`
  memory limit

`values/test.yaml` and `values/prod.yaml` define the full
`singleuser.profileList` because Helm replaces arrays. Keep the intended
default profile first in each environment.

## User Pod Hostname

User pod metadata names keep the KubeSpawner-managed `jupyter-{user_server}`
shape. This keeps pod names unique and preserves JupyterHub cleanup behavior.

The Hub sets `pod.spec.hostname` at spawn time from the sanitized JupyterHub
username, with the `js2-` prefix. For example, `julianp@access-ci.org` becomes
`js2-julianp-access-ci-org` inside the pod. This shortens terminal prompts
without exposing auth tokens or changing Kubernetes object names.

Existing user pods keep their old hostname until users restart their server.

`Use existing image` accepts fully-qualified non-Docker Hub image references.
`Build from Git repository` asks for a Git repository URL, then BinderHub and
repo2docker build and launch the image. Users do not need to copy a BinderHub
output image reference.

The current hub-test tutorial profiles launch remote notebooks through the
TRA230023 Outpost. Local hub-test singleuser egress policy applies only to
local profiles if they are reintroduced later.

Smoke test after a live `hub-test` upgrade:

- verify the profile selector shows only the two tutorial cards on desktop and
  mobile widths;
- select `AI-Unlocked Tutorial: JupyterLab + OpenCode`;
- verify no local user pod is created and the remote pod uses the AI-Unlocked
  image;
- verify the spawned server opens `/lab/workspaces/opencode`;
- select `AI-Unlocked Tutorial: marimo Notebook`;
- verify no local user pod is created and the remote pod uses the Marimo image;
- verify the spawned server opens `/marimo/`;
- verify `~/.agents/skills/marimo-pair/SKILL.md` exists;
- verify no `imgs` repository is auto-cloned into the user home;
- verify the user pod image matches the configured image reference;
- verify `hostname` inside the user pod returns `js2-<sanitized-username>`;
- verify `jhub-test/community-jhub-user-homes` remains `Bound`.

Automated profile smoke test:

```bash
KUBECONFIG=/path/to/community-hub.kubeconfig \
  scripts/community-profile-e2e.py \
  --hub-url https://hub.jetstream-cloud.org \
  --namespace jhub-prod
```

Use `--hub-url https://hub-test.jetstream-cloud.org --namespace jhub-test` for
the test hub. The script uses the live Hub API token in the `hub` Secret. It
spawns synthetic `community-e2e-*` users for normal profiles. For
`Build from Git repository`, it calls BinderHub at `/services/binder`, checks
the event stream, verifies the launched pod uses the internal build registry
prefix, and cleans up the launched user. The default BinderHub fixture is the
GitLab repo spec `gl/jetstream-cloud/jetstream2/eot/hubs/imgs/main`, which uses
a Quay-based Dockerfile under `binder/`. Override it with `--binder-provider`
and `--binder-spec`.

The test hub tutorial profiles are backed by the `TRA230023` Outpost. Validate them with `--remote-kubeconfig /home/exouser/.config/kube/tra230023-jhub-backend-01.kubeconfig --remote-namespace outpost`. The check verifies no local user pod is created, each remote pod uses the expected pinned image, and a command executes in each remote notebook.

Historical OpenCode evidence on 2026-05-06:

- Helm release `community-jhub-test` runs at revision `6`.
- Dummy-auth spawn created `jupyter-admin` with the then-current OpenCode
  image digest.
- The pod had label `community-profile=opencode` and ran on the `user-cpu`
  node group.
- https://hub-test.jetstream-cloud.org/user/admin/proxy/7681/ returned `200`
  and loaded `ttyd - Terminal`.
- Cleanup deleted the smoke-test `jupyter-admin` pod after validation.

## Image Building Profile

The community hubs use the enclave BinderHub and `jupyterhub-fancy-profiles`
pattern for Git repository image builds.

- Registry host:
  `registry-community-build.registry-community-build.svc.cluster.local`
- Registry bucket: `community-jhub-build-registry`
- Registry endpoint: `https://js2.jetstream-cloud.org:8001`
- JupyterHub service: `binder`
- BinderHub base URL: `/services/binder`
- Built image prefix:
  `registry-community-build.registry-community-build.svc.cluster.local/community/build-`
- Hub image:
  `quay.io/yuvipanda/z2jh-hub-with-fancy-profiles:z2jh-v4.0.0-fancy-profiles-sha-6ea91b2`
- BinderHub image:
  `quay.io/2i2c/binderhub-service:0.1.0-0.dev.git.301.h1f89f00`
- Docker-in-Docker image:
  `mirror.gcr.io/library/docker:27.5.1-dind`
- Node trust utility image:
  `mirror.gcr.io/library/alpine:3.20`
- Repo2docker build image:
  `quay.io/jupyterhub/repo2docker:2024.07.0`

BinderHub emits the built image reference in its event stream, but the
[BinderHub API docs](https://binderhub.readthedocs.io/en/latest/api.html#events)
document this as an internal implementation detail. Users should use the profile
UI repository field, wait for the build, and launch the server. Operators can
find the built image in BinderHub logs, the event stream, registry state, or the
launched pod `spec.containers[].image`.

Apply `projects/community/build/` resources directly before the Helm upgrade.
Use the apply order in `projects/community/build/README.md`.

The community hub profile UI offers:

- `CPU Environment`
- `OpenCode Environment`
- `DevOps Environment`
- `AI-Unlocked 26 Environment`
- `Marimo Environment`
- `Use existing image`
- `Build from Git repository`

Smoke test after a live upgrade:

- select `Build from Git repository` and build a small public Git repository;
- verify BinderHub creates a build pod in `jhub-test`;
- verify BinderHub pushes the built image to the build registry;
- verify the spawned user pod image uses the build registry prefix;
- select `Use existing image` and spawn from an accessible non-Docker Hub image
  reference;
- verify `CPU Environment`, `Marimo Environment`, and curated OpenCode-derived
  profiles still spawn;
- verify `jhub-test/community-jhub-user-homes` remains `Bound`.

## OpenStack Project Membership Login Gate

`values/openstack-authz.yaml` is an opt-in ACCESS login authorization overlay.
It keeps CILogon as the identity provider, then allows login only when the
JupyterHub username, for example `julianp@access-ci.org`, appears in effective
Keystone role assignments for an enabled configured project. The first configured
project is `TRA230023`.

Do not add this overlay to a live release until the membership-reader credential
passes these checks from a clean shell:

```bash
while read -r varname; do unset "$varname"; done < <(env | awk -F= '/^OS_/ {print $1}')
source /tmp/community-hub-membership-reader-openrc.sh

openstack token issue -f table
openstack project show TRA230023 -f json -c id -c name -c enabled
openstack role assignment list --names --effective --project TRA230023 -f json
```

If the downloaded app credential file contains `id=` and `secret=` fields rather
than `export OS_APPLICATION_CREDENTIAL_ID=...`, convert it into an unscoped
OpenRC first:

```bash
umask 077
source ~/.config/openstack/app-cred-magnum-debug-ro-2026-06-03.sh

cat > /tmp/community-hub-membership-reader-openrc.sh <<EOF
export OS_AUTH_TYPE=v3applicationcredential
export OS_AUTH_URL=https://js2.jetstream-cloud.org:5000/v3/
export OS_IDENTITY_API_VERSION=3
export OS_REGION_NAME=IU
export OS_INTERFACE=public
export OS_APPLICATION_CREDENTIAL_ID="$id"
export OS_APPLICATION_CREDENTIAL_SECRET="$secret"
EOF
```

Create the Kubernetes Secret only after the preflight succeeds:

```bash
source /tmp/community-hub-membership-reader-openrc.sh

kubectl -n jhub-test create secret generic community-openstack-membership-reader \
  --from-literal=application_credential_id="$OS_APPLICATION_CREDENTIAL_ID" \
  --from-literal=application_credential_secret="$OS_APPLICATION_CREDENTIAL_SECRET" \
  --dry-run=client -o yaml > /tmp/community-openstack-membership-reader.yaml
```

Encrypt or apply that Secret through the same environment-specific secret path as
other Community Hub runtime secrets. Do not commit plaintext credentials.

Render with the authz overlay after the ACCESS overlay:

```bash
helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.0.0 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-static-homes.yaml \
  --values projects/community/values/test-access.yaml \
  --values projects/community/values/openstack-authz.yaml \
  --values /tmp/test-access-secret.yaml
```

Expected failure modes:

- `404 Could not find Application Credential`: recreate or download the correct
  credential and re-run the clean-shell preflight.
- `403 identity:list_projects` or `403 identity:list_role_assignments`: the
  credential cannot read Keystone membership; use an operator-approved identity
  reader or an external sync job before enabling the overlay.
- Keystone timeout or refresh failure: the Hub uses an unexpired last-good cache;
  without one, login fails closed.

## Required Before Deployment

- CILogon OAuth client ID and client secret in a SOPS-encrypted values file
  before ACCESS-backed test or prod deploy. Request direct CILogon clients as
  `Jetstream2 DataHub & Workbench Test` and `Jetstream2 DataHub & Workbench`.
- ACCESS-backed `hub.cookieSecret` and `proxy.secretToken` in a SOPS-encrypted
  values file before ACCESS-backed test or prod deploy.
- Test access policy and prod allowlist plus admin user list before ACCESS-backed v1 access control.
- Static PersistentVolume for the Hub SQLite database, matching the Hub DB PVC.
- Object-storage container/bucket names for test and prod.
- Rclone sidecar and secret design that prevents notebook containers from
  receiving upstream object-store credentials.
- JS2 S3-compatible object-storage credentials for the temporary registry-cache
  Secret `community-jhub-registry-cache-s3`.
- Random HTTP secret for the temporary registry-cache Secret
  `community-jhub-registry-cache-http`.
- Grafana admin credentials in SOPS-encrypted values file
  `projects/community/secrets/monitoring.sops.yaml`.

The ArgoCD Application for the registry cache may be created before these
Secrets exist, but keep it manually gated and do not sync it until the backing
bucket and required Secrets are present.

## Storage Model

The first Helm smoke intentionally used no user PVCs:

```yaml
singleuser:
  storage:
    type: none
```

The Hub control-plane database remains SQLite-on-PVC for v1, but the PVC is
configured with `storageClassName: ""` so it must bind to a pre-created static
PV rather than dynamically provisioning storage.

The next storage tranche uses a static CephFS/Manila-backed PVC for
`/home/jovyan` and mounts only each user's KubeSpawner safe subPath:

```yaml
singleuser:
  storage:
    type: static
    static:
      pvcName: community-jhub-user-homes
      subPath: "{safe_username}"
```

Object storage is for scratch, export, VM interchange, and later backups. It is
not the authoritative notebook home in this path.

Live storage state on 2026-05-06:

- Manila share type `cephfsnativetype` exists.
- Manila share `community-jhub-user-homes` exists with UUID
  `ce32b9ba-1925-47ea-b51a-64f119d49f2c` and size `400Gi`.
- CephX access rule `e0d44777-cf3b-44cc-b4dd-12483949325b` is active.
- CephFS CSI release `community-ceph-csi-cephfs` is deployed in namespace
  `ceph-csi-cephfs`.
- Static PVC `jhub-test/community-jhub-user-homes` is `Bound` to PV
  `community-jhub-user-homes-test`.
- Helm release `community-jhub-test` runs at revision `6` with static homes
  enabled.
- Two-user smoke passed for `alice` and `bob`; test user pods were deleted after
  validation.

See `storage/ceph/README.md` before changing, recreating, or troubleshooting
the Manila share or CephFS CSI driver.

## Temporary Registry Cache

The project includes a temporary in-cluster pull-through cache chart at
`charts/registry-cache`. This is only a bridge until the Jetstream2 container
image registry is ready for this hub to consume.

Current cache scope:

- `quay.io` through service `community-registry-cache-quay`
- `ghcr.io` through service `community-registry-cache-ghcr`
- backing storage through the JS2 S3-compatible object-store endpoint
  https://js2.jetstream-cloud.org:8001
- no PVCs and no Docker Hub image sources
- no debug service port unless `debug.enabled` is explicitly set to `true`

Do not rewrite hub image references to the cache until the cache has a
node-reachable TLS endpoint and a canary node-level pull has passed. Keep this
as a runtime/cache concern, not a hub image naming concern, unless the
Jetstream2 container image registry contract requires a different path.

## Monitoring

Monitoring uses `prometheus-community/kube-prometheus-stack` chart `84.3.0`.
The first deployment is dashboard-only and cluster-local:

- Prometheus, Grafana, node exporter, and kube-state-metrics are enabled.
- Alertmanager is disabled.
- Prometheus and Grafana use ephemeral storage for v1.
- Grafana ingress is disabled.
- Grafana admin credentials come from
  `projects/community/secrets/monitoring.sops.yaml`.
- Grafana sidecars skip Kubernetes API TLS verification for now because the
  Magnum API certificate chain lacks the Authority Key Identifier required by
  the sidecar client. Remove this override when the cluster CA path is fixed.
- Grafana dashboard and datasource sidecars use distinct health ports to avoid
  binding the same default port in one pod.
- Rendered manifests must pass image-source validation and create no PVCs.
  Use a non-CRD render for image-source validation because CRD OpenAPI schema
  descriptions include `image` fields that are not container image references.
