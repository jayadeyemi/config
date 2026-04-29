# Ancillary Community JupyterHub Magnum Cluster

This OpenTofu/Terraform stack provisions the Magnum cluster for the Jetstream2
community JupyterHub in the Ancillary OpenStack project.

This scaffold is intentionally CPU-only for the MVP. GPU nodegroups should be
added only after quota and launch scope are confirmed.

## Prerequisites

- OpenTofu or Terraform installed locally
- Ancillary OpenStack application credential exported in the shell (`OS_*` env vars)
- Existing OpenStack keypair in the Ancillary project

## 1) Configure Variables

```bash
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
```

Set `keypair_name` to an existing keypair from:

```bash
openstack keypair list -f table
```

The selected Magnum template is:

- name: `kubernetes-1-33-jammy-fixed-labels`
- UUID: `ce4a54dd-7d3d-486c-ab61-71d7a02b3076`

## 2) Validate

```bash
terraform init -backend=false
terraform validate
```

## 3) Plan And Apply

Do not run this until the Ancillary app credential and keypair are confirmed.

```bash
terraform plan
terraform apply -parallelism=1
```

## 4) Export Kubeconfig

```bash
export KUBECONFIG="$(terraform output -raw kubeconfig_path)"
kubectl get nodes -o wide
```

If the Magnum API endpoint changes later, refresh kubeconfig with:

```bash
tmpdir="$(mktemp -d)"
openstack coe cluster config --dir "$tmpdir" ancillary-community-jhub
export KUBECONFIG="$tmpdir/config"
```

## Notes

- `monitoring_enabled` is intentionally `false`; monitoring is installed later
  through GitOps.
- `kube_dashboard_enabled` is intentionally `false`.
- Use `terraform apply -parallelism=1` for Magnum/CAPI operations.
- If CNI or pod DNS stalls, use the Calico recovery guidance in
  `docs/runbook.md`.
