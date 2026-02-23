# nairr250532 Magnum Cluster (OpenTofu)

This OpenTofu stack provisions the Magnum cluster and required nodegroups for
`nairr250532`.

## Prerequisites

- OpenTofu (`tofu`) installed
- OpenStack application credential exported in shell (`OS_*` env vars)
- Existing keypair in OpenStack

## 1) Initialize backend (OpenStack Swift)

Example:

```bash
tofu init \
  -backend-config="container=tfstate" \
  -backend-config="archive_container=tfstate" \
  -backend-config="key=magnum/nairr250532-main.tfstate"
```

## 2) Configure variables

```bash
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
```

Set `cluster_template_id` to the active Magnum template UUID.

## 3) Plan + apply

```bash
tofu plan
tofu apply
```

## 4) Export kubeconfig

```bash
kubeconfig_path=$(tofu output -raw kubeconfig_path)
export KUBECONFIG="$kubeconfig_path"
```

## Notes

- This stack is focused on cluster and nodegroup lifecycle only.
- Manila share and Ceph static PV details are managed in
  `projects/nairr250532/storage/ceph/`.
