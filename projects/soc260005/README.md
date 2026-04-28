# SOC260005 JupyterHub on Jetstream2

This guide describes how to set up a custom Kubernetes-backed JupyterHub cluster for `soc260005` on Jetstream2, while using the manifests and Helm values stored in this directory.

It covers:

- getting an unrestricted OpenStack application credential
- creating a Magnum Kubernetes cluster
- downloading and testing the kubeconfig
- adding a GPU node group with `g3.xl`
- applying the storage manifests under `storage/`
- applying the node label manifests under `node-labels/`
- installing the JupyterHub Helm chart with the production values in `values/`

> This is intended as a practical runbook. Adjust names, keypairs, quotas, and image/template versions as needed for your project and Jetstream2 environment.

## Prerequisites

You should have the following installed locally:

- `openstack`
- `kubectl`
- `helm`
- `sops`
- `jq` (optional, but useful)

You should also have:

- access to the target Jetstream2 project
- an SSH keypair uploaded to OpenStack
- sufficient quota for:
  - 3 control plane nodes
  - CPU worker nodes
  - at least one `g3.xl` GPU node
  - boot volumes and any attached storage

---

## 1. Get an unrestricted application credential

OpenStack expects environment variables to be set with authentication information. You can obtain these by following Jetstream2's instructions for setting up application credentials and an OpenRC file:

- [Setting up application credentials and openrc.sh for the Jetstream2 CLI](https://docs.jetstream-cloud.org/ui/cli/auth/#setting-up-application-credentials-and-openrcsh-for-the-jetstream2-cli)

> [!IMPORTANT]
> For this guide to work, you must create an **Unrestricted** application credential.
> In the **Create Application Credential** form, check the **Unrestricted (dangerous)** box.

After downloading the generated OpenRC file, load it into your shell:

```bash
source app-cred-name-openrc.sh
```

Verify the credential details:

```bash
openstack application credential show "$OS_APPLICATION_CREDENTIAL_ID"
```

You should see output similar to:

```bash
+--------------+------------------------------------+
| Field        | Value                              |
+--------------+------------------------------------+
| id           |                                    |
| name         | magnum_tut_improv                  |
| description  | None                               |
| project_id   |                                    |
| roles        | load-balancer_member reader member |
| unrestricted | True                               |
| access_rules | None                               |
| expires_at   | None                               |
+--------------+------------------------------------+
```

Before proceeding, confirm both of the following are true:

- the credential includes the `load-balancer_member` role
- the `unrestricted` field is `True`

---

## 2. Create a Magnum Kubernetes cluster

Set a cluster name for reuse in later commands:

```bash
export K8S_CLUSTER_NAME="soc260005-jhub"
```

Create the cluster:

```bash
openstack coe cluster create \
  --cluster-template kubernetes-1-33-jammy \
  --keypair user-at-projects \
  --master-flavor m3.quad \
  --flavor m3.quad \
  --master-count 3 \
  --node-count 1 \
  --labels auto_scaling_enabled=true,min_node_count=1,max_node_count=3,kube_dashboard_enabled=false,monitoring_enabled=false \
  "$K8S_CLUSTER_NAME"
```

Set variables for the CPU node group:

```bash
CPU_NODEGROUP_NAME="user-cpu"
CPU_NODEGROUP_FLAVOR="m3.large"
CPU_NODEGROUP_MIN_NODES=1
CPU_NODEGROUP_MAX_NODES=5
CPU_NODEGROUP_VOLUME_SIZE_GB=200
```

Create an additional autoscaling CPU worker node group for user workloads:

```bash
openstack coe nodegroup create "$K8S_CLUSTER_NAME" "$CPU_NODEGROUP_NAME" \
  --node-count "$CPU_NODEGROUP_MIN_NODES" --min-nodes "$CPU_NODEGROUP_MIN_NODES" --max-nodes "$CPU_NODEGROUP_MAX_NODES" \
  --flavor "$CPU_NODEGROUP_FLAVOR" --role worker \
  --labels auto_scaling_enabled=true,min_node_count=${CPU_NODEGROUP_MIN_NODES},max_node_count=${CPU_NODEGROUP_MAX_NODES},boot_volume_size=${CPU_NODEGROUP_VOLUME_SIZE_GB} \
  --merge-labels
```

Track progress:

```bash
openstack coe cluster show "$K8S_CLUSTER_NAME"
openstack coe nodegroup list "$K8S_CLUSTER_NAME"
```

Wait until the cluster and node groups reach a complete/healthy state before continuing.

---

## 3. Get the kubeconfig and test access to the cluster

Download the cluster config and store it locally:

```bash
tmpdir=$(mktemp -d)
openstack coe cluster config --dir "$tmpdir" "$K8S_CLUSTER_NAME"
mkdir -p kubeconfigs
mv "$tmpdir/config" "kubeconfigs/${K8S_CLUSTER_NAME}.kubeconfig"
chmod 600 "kubeconfigs/${K8S_CLUSTER_NAME}.kubeconfig"
rm -rf "$tmpdir"
export KUBECONFIG="$PWD/kubeconfigs/${K8S_CLUSTER_NAME}.kubeconfig"
```

Test Kubernetes access:

```bash
kubectl cluster-info
kubectl get nodes -o wide
kubectl get ns
```

You should see three control plane nodes and at least one worker node.

Example:

```bash
kubectl get nodes
# NAME                                            STATUS   ROLES           AGE   VERSION
# n487c-zhoux6zoqzls-control-plane-7xwc5          Ready    control-plane   20h   v1.31.0
# n487c-zhoux6zoqzls-control-plane-f88rc          Ready    control-plane   20h   v1.31.0
# n487c-zhoux6zoqzls-control-plane-vh6nq          Ready    control-plane   20h   v1.31.0
# n487c-zhoux6zoqzls-default-worker-sj2rw-9fxcp   Ready    <none>          20h   v1.31.0
```

---

## 4. Apply the storage manifests under `storage/` and test them

This project includes storage manifests under:

- `storage/ceph/`
- `storage/s3/`

### 4.1 Apply CephFS home storage manifests

Apply the Ceph manifests in this order:

```bash
kubectl apply -f projects/soc260005/storage/ceph/ceph-config.yaml
kubectl apply -f projects/soc260005/storage/ceph/ceph-home-rw-secret.yaml
kubectl apply -f projects/soc260005/storage/ceph/ceph-home-rw-pv.yaml
kubectl apply -f projects/soc260005/storage/ceph/ceph-home-rw-pvc.yaml
```

Verify they exist:

```bash
kubectl get configmap,secret,pv,pvc -A | grep -E 'ceph|soc260005|home-rw'
```

Inspect the PVC directly if needed:

```bash
kubectl get pvc ceph-home-rw-pvc
kubectl describe pvc ceph-home-rw-pvc
kubectl get pv ceph-home-rw-pv
```

Expected result:

- the PV exists
- the PVC is `Bound`
- the Ceph config and secret are present

### 4.2 Review or apply S3 static provisioning manifests if needed

The S3-related files are stored under:

- `projects/soc260005/storage/s3/`

Review the README there before applying anything:

```bash
cat projects/soc260005/storage/s3/README.md
```

If those manifests are part of your deployment plan, apply them explicitly and verify the resulting resources with `kubectl get` / `kubectl describe`.

---

## 5. Add a GPU node group with flavor `g3.xl`

List the current node groups:

```bash
openstack coe nodegroup list "$K8S_CLUSTER_NAME"
```

Set variables for the GPU node group:

```bash
GPU_NODEGROUP_NAME="user-gpu"
GPU_NODEGROUP_FLAVOR="g3.xl"
GPU_NODEGROUP_MIN_NODES=1
GPU_NODEGROUP_MAX_NODES=3
GPU_NODEGROUP_VOLUME_SIZE_GB=200
```

Create the GPU node group:

```bash
openstack coe nodegroup create "$K8S_CLUSTER_NAME" "$GPU_NODEGROUP_NAME" \
  --node-count "$GPU_NODEGROUP_MIN_NODES" \
  --min-nodes "$GPU_NODEGROUP_MIN_NODES" \
  --max-nodes "$GPU_NODEGROUP_MAX_NODES" \
  --role worker \
  --flavor "$GPU_NODEGROUP_FLAVOR" \
  --merge-labels \
  --labels "boot_volume_size=${GPU_NODEGROUP_VOLUME_SIZE_GB},auto_scaling_enabled=true,min_node_count=${GPU_NODEGROUP_MIN_NODES},max_node_count=${GPU_NODEGROUP_MAX_NODES}"
```

Wait a few minutes, then confirm the node group exists:

```bash
openstack coe nodegroup list "$K8S_CLUSTER_NAME"
```

Confirm Kubernetes sees the GPU node:

```bash
kubectl get nodes -o wide
```

You should now see an additional GPU node.

---

## 6. Apply the node-label manifests under `node-labels/` and verify MIG

The GPU/MIG node labeling manifest is stored at:

- `projects/soc260005/node-labels/mig-node-group-labels.yaml`

This defines a `NodeFeatureRule` that labels nodes matching the GPU worker naming pattern and requests the MIG strategy:

- `hub.jupyter.org/node-purpose=user-gpu`
- `soc260005.projects.jetstream-cloud.org/mig-node=true`
- `nvidia.com/mig.config=all-1g.10gb`
- `nvidia.com/mig.strategy=single`

### 6.1 Confirm GPUs are not yet partitioned with MIG

Before applying the rule, check the current GPU view:

```bash
kubectl exec -it -n gpu-operator ds/nvidia-driver-daemonset -- nvidia-smi -L
# GPU 0: NVIDIA A100-SXM4-40GB (UUID: GPU-371ba4c6-80fc-3303-e19c-4d633800ef1d)
```

### 6.2 Apply the node label manifest

```bash
kubectl apply -f projects/soc260005/node-labels/mig-node-group-labels.yaml
```

Confirm the resource exists:

```bash
kubectl get nodefeaturerule -A
kubectl get nodefeaturerule mig-node-group-labels -o yaml
```

### 6.3 Watch the MIG manager logs

```bash
kubectl logs -n gpu-operator --follow -l app=nvidia-mig-manager -c nvidia-mig-manager
```

### 6.4 Confirm MIG was applied

Check the node labels:

```bash
kubectl get nodes --show-labels | grep -E 'gpu|mig|user-gpu'
```

Check GPU partitioning again:

```bash
kubectl exec -it -n gpu-operator ds/nvidia-driver-daemonset -- nvidia-smi -L
# GPU 0: NVIDIA A100-SXM4-40GB (UUID: GPU-371ba4c6-80fc-3303-e19c-4d633800ef1d)
#   MIG 1g.10gb     Device  0: (UUID: MIG-2ebff98f-db4c-591e-aeb2-7b4d11a13d18)
#   MIG 1g.10gb     Device  1: (UUID: MIG-2238baec-29f3-5350-a770-43f413b11c9f)
#   MIG 1g.10gb     Device  2: (UUID: MIG-8832cd29-fb05-59a6-a052-19ad00e70374)
#   MIG 1g.10gb     Device  3: (UUID: MIG-fc83eecb-bceb-5fe0-a5a7-6d350a659ccf)
```

If the MIG devices are visible, the GPU is now partitioned and ready for shared use.

---

## 7. Install the JupyterHub Helm chart with the production values

This repository stores the JupyterHub configuration in:

- `projects/soc260005/values/base.yaml`
- `projects/soc260005/values/prod.yaml`
- `projects/soc260005/secrets/prod.sops.yaml`

### 7.1 Add the JupyterHub Helm repository

```bash
helm repo add jupyterhub https://hub.jupyter.org/helm-chart/
helm repo update
```

### 7.2 Decrypt the production secrets to a temporary file

```bash
tmp_secrets=$(mktemp)
sops -d projects/soc260005/secrets/prod.sops.yaml > "$tmp_secrets"
```

### 7.3 Install or upgrade JupyterHub

```bash
helm upgrade --install jhub-prod jupyterhub/jupyterhub \
  --namespace jhub-prod --create-namespace \
  --version 4.3.2 \
  --timeout 15m0s --history-max 0 \
  --values projects/soc260005/values/base.yaml \
  --values projects/soc260005/values/prod.yaml \
  --values "$tmp_secrets"
```

Remove the temporary decrypted secrets file afterward:

```bash
shred -u "$tmp_secrets"
```

### 7.4 Test the JupyterHub deployment

Check Helm status:

```bash
helm list -n jhub-prod
helm status jhub-prod -n jhub-prod
```

Check pods:

```bash
kubectl get pods -n jhub-prod
```

Common resources to inspect:

```bash
kubectl get all -n jhub-prod
kubectl get ingress,svc -n jhub-prod
kubectl describe pod -n jhub-prod <pod-name>
```

Expected result:

- hub, proxy, and user-scheduler pods become ready
- the namespace `jhub-prod` contains the expected services and config
- users can spawn notebooks once authentication, storage, and scheduling are working as intended

---

## 8. Post-install validation checklist

After installation, validate the full workflow:

### Cluster

```bash
kubectl get nodes
kubectl get pods -A
```

### Storage

```bash
kubectl get pv,pvc
```

### GPU / MIG

```bash
kubectl get nodefeaturerule
kubectl get nodes --show-labels | grep user-gpu
kubectl exec -it -n gpu-operator ds/nvidia-driver-daemonset -- nvidia-smi -L
```

### JupyterHub

```bash
helm status jhub-prod -n jhub-prod
kubectl get pods -n jhub-prod
kubectl logs -n jhub-prod deploy/hub
```

---

## 9. Clean the environment

When you are done testing, you can tear down the environment in the reverse order: remove JupyterHub, clean Kubernetes resources, delete the added node groups, and finally delete the Magnum cluster.

### 9.1 Remove the JupyterHub Helm release

```bash
helm uninstall jhub-prod -n jhub-prod
```

Confirm the release is gone:

```bash
helm list -n jhub-prod
kubectl get pods -n jhub-prod
```

If the namespace is no longer needed, delete it:

```bash
kubectl delete namespace jhub-prod --wait=true
```

### 9.2 Clean Kubernetes resources applied manually

Remove the node-label manifest:

```bash
kubectl delete -f projects/soc260005/node-labels/mig-node-group-labels.yaml
```

Remove the Ceph storage resources:

```bash
kubectl delete -f projects/soc260005/storage/ceph/ceph-home-rw-pvc.yaml
kubectl delete -f projects/soc260005/storage/ceph/ceph-home-rw-pv.yaml
kubectl delete -f projects/soc260005/storage/ceph/ceph-home-rw-secret.yaml
kubectl delete -f projects/soc260005/storage/ceph/ceph-config.yaml
```

If you applied any S3 manifests from `projects/soc260005/storage/s3/`, delete those as well.

Verify cleanup:

```bash
kubectl get all -A | grep jhub || true
kubectl get pv,pvc -A | grep -E 'ceph|soc260005|home-rw' || true
kubectl get nodefeaturerule -A | grep mig-node-group-labels || true
```

### 9.3 Delete the two added node groups

Delete the CPU node group:

```bash
openstack coe nodegroup delete "$K8S_CLUSTER_NAME" "$CPU_NODEGROUP_NAME"
```

Delete the GPU node group:

```bash
openstack coe nodegroup delete "$K8S_CLUSTER_NAME" "$GPU_NODEGROUP_NAME"
```

Confirm they are gone:

```bash
openstack coe nodegroup list "$K8S_CLUSTER_NAME"
```

Wait until the node groups are fully removed before deleting the cluster.

### 9.4 Delete the Magnum cluster

```bash
openstack coe cluster delete "$K8S_CLUSTER_NAME"
```

Confirm deletion:

```bash
openstack coe cluster list | grep "$K8S_CLUSTER_NAME" || true
```

> [!WARNING]
> Deleting the Magnum cluster may return before all dependent OpenStack resources are fully gone.
> Wait for any load balancers, floating IPs, ports, volumes, and instances associated with the cluster to finish deleting before considering teardown complete or attempting to recreate the environment with the same names.

If you exported `KUBECONFIG` for this cluster, you can also remove the local file afterward:

```bash
rm -f "kubeconfigs/${K8S_CLUSTER_NAME}.kubeconfig"
unset KUBECONFIG
```

---

## File layout in this directory

```text
projects/soc260005/
├── node-labels/
│   └── mig-node-group-labels.yaml
├── secrets/
│   ├── prod.sops.yaml
│   └── staging.sops.yaml
├── storage/
│   ├── ceph/
│   └── s3/
└── values/
    ├── base.yaml
    ├── prod.yaml
    └── staging.yaml
```

---

## Notes

- The production JupyterHub install in this guide is Helm-managed and uses the same values stored in this repo.
- If you later move management to another system, keep Helm values, secrets handling, storage manifests, and node labeling manifests under version control.
- Apply changes incrementally and validate each layer before proceeding:
  1. cluster
  2. storage
  3. GPU node group
  4. MIG labeling
  5. JupyterHub install
