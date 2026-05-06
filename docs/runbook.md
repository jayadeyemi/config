# SOC260005 Hub Runbook

For SOC260005 troubleshooting, see:
- `config/docs/troubleshooting-jhub-nodegroup-change.md` (historical staging NodePort + edge VM incident)
- `config/docs/troubleshooting-octavia-loadbalancer.md` (current OpenStack LoadBalancer / Octavia path for staging and prod)
- `config/docs/troubleshooting-soc260005-magnum-jhub-deletion.md` (stuck Magnum-backed JupyterHub cluster deletion and manual recovery steps)

## 1) Create Cluster

```bash
openstack coe cluster create \
  --cluster-template kubernetes-1-33-jammy \
  --keypair user-at-projects \
  --master-flavor m3.quad \
  --flavor m3.quad \
  --master-count 3 \
  --node-count 1 \
  --labels auto_scaling_enabled=true,min_node_count=1,max_node_count=3,kube_dashboard_enabled=false,monitoring_enabled=false \
  soc260005-jhub

openstack coe nodegroup create soc260005-jhub user-cpu \
  --node-count 1 --min-nodes 1 --max-nodes 5 \
  --flavor m3.quad --role worker \
  --labels auto_scaling_enabled=true,min_node_count=1,max_node_count=5,boot_volume_size=200 \
  --merge-labels
```

## 2) Get Kubeconfig

```bash
tmpdir=$(mktemp -d)
openstack coe cluster config --dir "$tmpdir" soc260005-jhub
mv "$tmpdir/config" kubeconfigs/soc260005-jhub.kubeconfig
chmod 600 kubeconfigs/soc260005-jhub.kubeconfig
rm -rf "$tmpdir"
export KUBECONFIG="$PWD/kubeconfigs/soc260005-jhub.kubeconfig"
```

## 3) Apply CephFS Home Storage

Apply manifests under `projects/soc260005/storage/ceph/`:

```bash
kubectl apply -f projects/soc260005/storage/ceph/ceph-config.yaml
kubectl apply -f projects/soc260005/storage/ceph/ceph-home-rw-secret.yaml
kubectl apply -f projects/soc260005/storage/ceph/ceph-home-rw-pv.yaml
kubectl apply -f projects/soc260005/storage/ceph/ceph-home-rw-pvc.yaml
```

## 4) Helm Bootstrap (one-time)

Use Helm once to bootstrap and validate quickly before handing ownership to ArgoCD.

```bash
helm repo add jupyterhub https://hub.jupyter.org/helm-chart/
helm repo update

tmp_secrets=$(mktemp)
sops -d projects/soc260005/secrets/staging.sops.yaml > "$tmp_secrets"
helm upgrade --install jhub-staging jupyterhub/jupyterhub \
  --namespace jhub-staging --create-namespace \
  --version 4.3.2 \
  --timeout 15m0s --history-max 0 \
  --values projects/soc260005/values/base.yaml \
  --values projects/soc260005/values/staging.yaml \
  --values "$tmp_secrets"
shred -u "$tmp_secrets"
```

## 5) Install ArgoCD

```bash
ARGOCD_VERSION=v3.3.9

kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --server-side=true -n argocd -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
kubectl -n argocd rollout status deploy/argocd-server --timeout=600s
kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=600s
```

## 6) Enable SOPS + Helm CMP Plugin

Create AGE secret from local key:

```bash
kubectl -n argocd create secret generic sops-age-key \
  --from-file=keys.txt=~/.config/sops/age/keys.txt \
  --dry-run=client -o yaml | kubectl apply -f -
```

Patch repo-server to install `sops`, mount AGE key, and add a CMP sidecar:

```bash
kubectl -n argocd patch deployment argocd-repo-server --type='json' -p='[
  {"op":"add","path":"/spec/template/spec/volumes/-","value":{"name":"custom-tools","emptyDir":{}}},
  {"op":"add","path":"/spec/template/spec/volumes/-","value":{"name":"sops-age","secret":{"secretName":"sops-age-key"}}},
  {"op":"add","path":"/spec/template/spec/initContainers/-","value":{
    "name":"install-sops",
    "image":"quay.io/argoproj/argocd:v3.3.9",
    "securityContext":{"runAsUser":0,"runAsGroup":0},
    "command":["/bin/sh","-c"],
    "args":["set -e; apt-get update; apt-get install -y curl ca-certificates; mkdir -p /home/argocd/.local/bin; curl -L -o /home/argocd/.local/bin/sops https://github.com/getsops/sops/releases/download/v3.9.4/sops-v3.9.4.linux.amd64; chmod +x /home/argocd/.local/bin/sops;"],
    "volumeMounts":[{"name":"custom-tools","mountPath":"/home/argocd/.local"}]
  }},
  {"op":"add","path":"/spec/template/spec/containers/0/volumeMounts/-","value":{"name":"custom-tools","mountPath":"/home/argocd/.local"}},
  {"op":"add","path":"/spec/template/spec/containers/0/volumeMounts/-","value":{"name":"sops-age","mountPath":"/home/argocd/.config/sops/age","readOnly":true}},
  {"op":"add","path":"/spec/template/spec/containers/0/env/-","value":{"name":"PATH","value":"/home/argocd/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"}}
]'
```

Create CMP plugin config:

```bash
cat <<'EOF' | kubectl apply -n argocd -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-cmp-cm
data:
  plugin.yaml: |
    apiVersion: argoproj.io/v1alpha1
    kind: ConfigManagementPlugin
    metadata:
      name: helm-secrets
    spec:
      generate:
        command: ["bash", "-lc"]
        args:
          - |
            set -euo pipefail
            export HOME=/tmp
            export HELM_CONFIG_HOME=/tmp/helm
            export HELM_CACHE_HOME=/tmp/helm/cache
            export HELM_DATA_HOME=/tmp/helm/data
            export PATH=/home/argocd/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
            export SOPS_AGE_KEY_FILE=/home/argocd/.config/sops/age/keys.txt
            HELM_CHART="${ARGOCD_ENV_HELM_CHART:-${HELM_CHART:-}}"
            HELM_VERSION="${ARGOCD_ENV_HELM_VERSION:-${HELM_VERSION:-}}"
            values_args=()
            tmp_files=()
            cleanup() {
              rm -f "${tmp_files[@]:-}"
            }
            trap cleanup EXIT
            for i in 1 2 3 4 5 6 7 8 9 10; do
              argocd_env_name="ARGOCD_ENV_VALUES_${i}"
              fallback_env_name="VALUES_${i}"
              value_path="${!argocd_env_name:-}"
              if [ -z "$value_path" ]; then
                value_path="${!fallback_env_name:-}"
              fi
              if [ -z "$value_path" ]; then
                continue
              fi
              if [[ "$value_path" == *.sops.yaml || "$value_path" == *.sops.yml ]]; then
                tmp_values=$(mktemp)
                sops -d "$value_path" > "$tmp_values"
                tmp_files+=("$tmp_values")
                values_args+=(--values "$tmp_values")
              else
                values_args+=(--values "$value_path")
              fi
            done
            if [ "${#values_args[@]}" -eq 0 ]; then
              echo "at least one VALUES_N file is required" >&2
              exit 1
            fi
            if [[ "$HELM_CHART" == jupyterhub/* ]]; then
              helm repo add jupyterhub https://hub.jupyter.org/helm-chart/ >/dev/null
              helm repo update >/dev/null
            fi
            if [[ "$HELM_CHART" == prometheus-community/* ]]; then
              helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
              helm repo update >/dev/null
            fi
            helm_args=(template "$ARGOCD_APP_NAME" "$HELM_CHART" --namespace "$ARGOCD_APP_NAMESPACE" --include-crds)
            if [ -n "$HELM_VERSION" ]; then
              helm_args+=(--version "$HELM_VERSION")
            fi
            helm "${helm_args[@]}" "${values_args[@]}"
EOF
```

Add `argocd-cmp-server` sidecar and rollout:

```bash
kubectl -n argocd patch deployment argocd-repo-server --type='json' -p='[
  {"op":"add","path":"/spec/template/spec/volumes/-","value":{"name":"cmp-config","configMap":{"name":"argocd-cmp-cm"}}},
  {"op":"add","path":"/spec/template/spec/volumes/-","value":{"name":"cmp-tmp","emptyDir":{}}},
  {"op":"add","path":"/spec/template/spec/containers/-","value":{
    "name":"argocd-cmp-server",
    "image":"quay.io/argoproj/argocd:v3.3.9",
    "command":["/var/run/argocd/argocd-cmp-server"],
    "securityContext":{"runAsNonRoot":true,"runAsUser":999},
    "volumeMounts":[
      {"name":"cmp-config","mountPath":"/home/argocd/cmp-server/config"},
      {"name":"cmp-tmp","mountPath":"/tmp"},
      {"name":"custom-tools","mountPath":"/home/argocd/.local"},
      {"name":"sops-age","mountPath":"/home/argocd/.config/sops/age","readOnly":true},
      {"name":"plugins","mountPath":"/home/argocd/cmp-server/plugins"},
      {"name":"var-files","mountPath":"/var/run/argocd"}
    ]
  }}
]'

kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=900s
```

## 7) Bootstrap App-of-Apps

The GitOps repo contains:
- root app: `argo/root/app-of-apps.yaml`
- child app: `argo/apps/hubs/soc260005-staging.yaml`

From the GitOps repo root, apply root app:

```bash
kubectl apply -n argocd -f argo/root/app-of-apps.yaml
```

## 8) Handoff From Helm to ArgoCD

If staging already exists from Helm, ArgoCD can hit immutable field errors. Clean handoff:

```bash
helm uninstall jhub-staging -n jhub-staging
kubectl patch app -n argocd soc260005-staging --type merge \
  -p '{"operation":{"sync":{"prune":true,"syncOptions":["CreateNamespace=true"]}}}'
```

Then verify:

```bash
kubectl get applications -n argocd -o wide
```

Expected: `hub-apps` and `soc260005-staging` are `Synced` and `Healthy`.

## 9) DNS and TLS

After Argo re-creates `proxy-public`, the external IP may change.

Current steady state for SOC260005:

- `jhub-staging/proxy-public` is a `LoadBalancer` Service
- `jhub-prod/proxy-public` is a `LoadBalancer` Service
- public DNS points directly to the OpenStack Octavia floating IP for each hub
- the old staging and prod edge VM / HAProxy paths are retired

Current public hostnames:

- staging: `staging.soc260005.projects.jetstream-cloud.org`
- prod: `hub.soc260005.projects.jetstream-cloud.org`

If a hub becomes unreachable after Magnum worker/nodegroup changes, see:
- `config/docs/troubleshooting-octavia-loadbalancer.md` for the current LoadBalancer-based setup
- `config/docs/troubleshooting-jhub-nodegroup-change.md` for the retired NodePort + edge VM setup

Check current Service and DNS state:

```bash
kubectl get svc -n jhub-staging proxy-public -o wide
kubectl get svc -n jhub-prod proxy-public -o wide
openstack recordset list soc260005.projects.jetstream-cloud.org. --fit-width
```

Update the DNS A record if the active Octavia floating IP changes:

- `staging.soc260005.projects.jetstream-cloud.org`
- `hub.soc260005.projects.jetstream-cloud.org`

## 10) Smoke Test

For staging, run:

```bash
scripts/smoke-test-staging.sh
```

This checks:
- Argo app sync/health
- JupyterHub core pods/deployments
- `proxy-public` external IP
- HTTPS response from `/hub/`

For prod, run equivalent direct checks:

```bash
kubectl -n argocd get application hub-apps soc260005-prod
kubectl -n jhub-prod get pods -o wide
kubectl -n jhub-prod get svc proxy-public -o wide
curl -I http://hub.soc260005.projects.jetstream-cloud.org
curl -kI https://hub.soc260005.projects.jetstream-cloud.org
```

## 11) Promotion Model

- Staging tracks `main` for fast iteration.
- Prod tracks immutable release tags.
- Do not point `soc260005-staging` to a long-lived `staging` branch.
- Decision record: `docs/decisions/0001-soc260005-argocd-revision-strategy.md`

Suggested tag format:

```text
soc260005-prod-vYYYY-MM-DDTHHMMZ
```

Example:

```bash
git checkout main
git pull --ff-only origin main
git tag -a soc260005-prod-v2026-02-12T2230Z -m "SOC260005 prod release"
git push origin soc260005-prod-v2026-02-12T2230Z
```

Recommended prod promotion workflow:

1. Merge the desired config change to `config` `main`.
2. Create and push a new immutable `soc260005-prod-v...` tag in `config`.
3. Update `gitops/argo/apps/hubs/soc260005-prod.yaml` so `spec.source.targetRevision` points to that tag.
4. Merge the GitOps change.
5. Verify `hub-apps` and `soc260005-prod` return to `Synced` / `Healthy`.
6. Validate the public URL:
   - `curl -I http://hub.soc260005.projects.jetstream-cloud.org`
   - `curl -kI https://hub.soc260005.projects.jetstream-cloud.org`

See `config/docs/troubleshooting-jhub-nodegroup-change.md` for the historical NodePort incident and `config/docs/troubleshooting-octavia-loadbalancer.md` for the current LoadBalancer-based public path.

## 12) NAIRR250532 Main Hub (OpenTofu + ArgoCD)

This hub uses:
- Config repo: `projects/nairr250532/*`
- GitOps app: `argo/apps/hubs/nairr250532-main.yaml`
- Namespace: `jhub`
- Hostname: `hub.nairr250532.projects.jetstream-cloud.org`

### 12.1) OpenStack app credential

Store credential env in:

- `secrets/openstack/app-cred-nairr250532-openrc.env` (SOPS-encrypted)

Load it:

```bash
set -a
source <(sops --input-type dotenv --output-type dotenv -d \
  ./secrets/openstack/app-cred-nairr250532-openrc.env)
set +a
```

### 12.2) Provision Magnum cluster with OpenTofu

Use:

- `infrastructure/opentofu/magnum/nairr250532/`

Pre-req checks (project `NAIRR250532`):

```bash
openstack coe cluster list -f json
openstack keypair list -f table
openstack network show auto_allocated_network -f value -c id -c name
```

If keypair `user-at-projects` is not present, either:
- create/import one with that name, or
- set `keypair_name` in `terraform.tfvars` to an existing keypair.

For this template, set these cluster labels explicitly in `terraform.tfvars`:
- `kube_dashboard_enabled = "false"`
- `monitoring_enabled = "false"`

State backend note:

- `backend "swift"` is not supported by Terraform/OpenTofu v1.3+.
- This module runs with local state (`terraform.tfstate`) for now.
- Keep `tfstate` Swift container available for future migration to a supported remote backend.

Run Terraform:

```bash
cd infrastructure/opentofu/magnum/nairr250532
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars

terraform init
terraform validate
terraform plan
terraform apply -parallelism=1
```

Scripted sequential option (recommended when Magnum/CAPI updates are flaky):

```bash
OPENRC_FILE=~/.config/openstack/app-cred-nairr250532-openrc.sh \
  scripts/provision-nairr250532-cluster.sh
```

By default the script reconciles only `user-cpu` and `user-gpu-1`. To include `user-gpu-2`, set:

```bash
CREATE_USER_GPU_2=true scripts/provision-nairr250532-cluster.sh
```

Export kubeconfig:

```bash
export KUBECONFIG="$(terraform output -raw kubeconfig_path)"
```

If `kubectl` starts failing later and Magnum reports a different API endpoint IP, refresh kubeconfig directly from Magnum:

```bash
tmpdir=$(mktemp -d)
openstack coe cluster config --dir "$tmpdir" nairr250532-jhub
export KUBECONFIG="$tmpdir/config"
kubectl get nodes -o wide
```

Troubleshooting (CAPI bootstrap stall):

If cluster status remains `CREATE_IN_PROGRESS`, verify node readiness early:

```bash
tmpdir=$(mktemp -d)
openstack coe cluster config --dir "$tmpdir" nairr250532-jhub
KUBECONFIG="$tmpdir/config" kubectl get nodes -o wide
KUBECONFIG="$tmpdir/config" kubectl get pods -n kube-system -o wide
```

If the control-plane node is `NotReady` with `NetworkPluginNotReady` and no Calico pods are present, install Calico:

```bash
KUBECONFIG="$tmpdir/config" kubectl apply -f \
  https://raw.githubusercontent.com/projectcalico/calico/v3.29.2/manifests/calico.yaml
```

Then re-check:

```bash
KUBECONFIG="$tmpdir/config" kubectl get nodes -o wide
```

Troubleshooting (pods cannot resolve DNS, `no servers could be reached`):

- Symptom pattern:
  - `nslookup kubernetes.default.svc.cluster.local` times out from pods.
  - Direct lookup to one CoreDNS pod IP works, but another CoreDNS pod IP times out.
  - Calico node routes only show local pod CIDRs and no remote pod CIDR routes.
- Root cause seen on this cluster:
  - Calico IPPool was `ipipMode: Always` with missing cross-node routes on CAPI nodes.
- Recovery:

```bash
kubectl get ippools.crd.projectcalico.org -o yaml
kubectl patch ippools.crd.projectcalico.org default-ipv4-ippool \
  --type merge \
  -p '{"spec":{"ipipMode":"Never","vxlanMode":"Always"}}'
kubectl -n calico-system rollout restart ds/calico-node
kubectl -n calico-system rollout status ds/calico-node --timeout=300s
```

Validate:

```bash
kubectl -n jhub run dns-diag --image=busybox:1.36 --restart=Never --rm -i \
  --command -- sh -lc 'nslookup kubernetes.default.svc.cluster.local'
```

Terraform/CAPI race note:

- Magnum-backed CAPI nodegroup updates can fail when Terraform runs multiple operations concurrently.
- If you see errors like `UPGRADE FAILED: release: already exists`, rerun with low parallelism:

```bash
terraform apply -parallelism=1
```

Magnum stale-state note:

- If cluster status remains `UPDATE_IN_PROGRESS`/`CREATE_IN_PROGRESS` and `updated_at` does not change for an extended period, Magnum orchestration is stalled.
- In that case, stop Terraform/script wait loops and recover with operator actions (for example cluster rollback if supported, or cluster delete/recreate), then re-run provisioning.

### 12.3) Create Manila share (project `NAIRR250532`) and fill Ceph manifests

Create share + CephX access:

```bash
openstack share create CEPHFS 400 \
  --name nairr250532-home-rw \
  --share-type cephfsnativetype \
  --wait

openstack share access create nairr250532-home-rw cephx nairr250532-home-rw --wait
```

Populate these files with real values from the new share:

- `projects/nairr250532/storage/ceph/ceph-config.yaml`
- `projects/nairr250532/storage/ceph/ceph-home-rw-secret.yaml`
- `projects/nairr250532/storage/ceph/ceph-home-rw-pv.yaml`
- `projects/nairr250532/storage/ceph/ceph-home-rw-pvc.yaml`

Apply:

```bash
kubectl apply -f projects/nairr250532/storage/ceph/ceph-config.yaml
kubectl apply -f projects/nairr250532/storage/ceph/ceph-home-rw-secret.yaml
kubectl apply -f projects/nairr250532/storage/ceph/ceph-home-rw-pv.yaml
kubectl apply -f projects/nairr250532/storage/ceph/ceph-home-rw-pvc.yaml
```

### 12.4) Bootstrap Argo main app

Before sync, verify `projects/nairr250532/secrets/prod.sops.yaml` does not contain placeholders:

```bash
sops -d projects/nairr250532/secrets/prod.sops.yaml
```

Required:
- `hub.cookieSecret` must be a real even-length hex string (recommend 64 hex chars).
- `proxy.secretToken` should be a real random secret (recommend 64 hex chars).
- GitHub OAuth values must be real credentials, not `REPLACE_*`.

From the GitOps repo root, ensure root app-of-apps is already applied:

```bash
kubectl apply -n argocd -f argo/root/app-of-apps.yaml
kubectl get app -n argocd nairr250532-main -o wide
```

### 12.5) DNS and smoke test

```bash
kubectl get svc -n jhub proxy-public -o wide
openstack recordset list nairr250532.projects.jetstream-cloud.org. --fit-width
```

Point `hub.nairr250532.projects.jetstream-cloud.org` to the `proxy-public` external IP.

Run validation:

```bash
scripts/smoke-test-main.sh
```
