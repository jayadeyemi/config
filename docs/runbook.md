# SOC260005 Staging Runbook

## Cluster Creation

Create a CPU-first cluster and disable optional addons that can delay Magnum
completion:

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
```

Then add a worker nodegroup for user workloads:

```bash
openstack coe nodegroup create soc260005-jhub user-cpu \
  --node-count 1 --min-nodes 1 --max-nodes 5 \
  --flavor m3.quad --role worker \
  --labels auto_scaling_enabled=true,min_node_count=1,max_node_count=5,boot_volume_size=200 \
  --merge-labels
```

## Kubeconfig

```bash
tmpdir=$(mktemp -d)
openstack coe cluster config --dir "$tmpdir" soc260005-jhub
mv "$tmpdir/config" kubeconfigs/soc260005-jhub.kubeconfig
chmod 600 kubeconfigs/soc260005-jhub.kubeconfig
rm -rf "$tmpdir"
export KUBECONFIG="$PWD/kubeconfigs/soc260005-jhub.kubeconfig"
```

## CephFS Home Storage

Create Manila share, grant cephx RW, then apply static PV/PVC + secret manifests
in `projects/soc260005/storage/ceph/`.

## Helm Deploy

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

## DNS and TLS

Point `staging.soc260005.projects.jetstream-cloud.org` to
`proxy-public` external IP, then restart autohttps once DNS resolves.
