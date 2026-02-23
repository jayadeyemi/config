# nairr250532 Main Hub Implementation Checklist

## SOPS and Secret Policy
- [x] Update `config/sops/.sops.yaml` to include both enclave AGE recipients
- [x] Re-encrypt existing `soc260005` SOPS files with both recipients
- [x] Create `projects/nairr250532/secrets/prod.sops.yaml` with NAIRR full secret shape
- [x] Create `secrets/openstack/app-cred-nairr250532-openrc.env` (SOPS-encrypted app credential)

## OpenTofu Cluster IaC
- [x] Add `infrastructure/opentofu/magnum/nairr250532/` scaffold
- [x] Document state backend approach (use local state; Swift backend removed in Terraform/OpenTofu >= 1.3)
- [x] Implement cluster + nodegroup resources (`user-cpu`, `user-gpu-1`, `user-gpu-2`)
- [x] Install OpenTofu CLI locally (`tofu v1.11.5`)
- [x] Create Swift container `tfstate` (kept for future remote-state option)
- [x] Generate `terraform.tfvars` and set `cluster_template_id` (`kubernetes-1-33-jammy`)
- [x] Set cluster labels to disable dashboard/monitoring (`kube_dashboard_enabled=false`, `monitoring_enabled=false`)
- [x] Create or select a valid keypair in project `NAIRR250532` (`user-at-projects`)
- [x] Run `terraform init` (local state)
- [x] Validate with `terraform validate` and `terraform plan`
- [x] Apply cluster + nodegroups with `terraform apply`/scripted provisioning path
- [x] Test kubeconfig early and inspect node readiness
- [x] Apply Calico CNI manually when node reported `NetworkPluginNotReady`
- [x] If Magnum status lags, verify readiness via kubeconfig once 1 control-plane + 1 worker are up
- [x] Add script-based sequential provisioning path (`scripts/provision-nairr250532-cluster.sh`)
- [x] Align script defaults with current scope (`user-cpu` + `user-gpu-1` only; optional `user-gpu-2` via env flag)
- [x] Delete and recreate cluster once cleanly, then rerun script provisioning
- [x] Resolve Magnum stale orchestration state (`*_IN_PROGRESS` with unchanged `updated_at`) so nodegroups can converge
- [x] Create `user-cpu` nodegroup (m3.quad) and verify worker node joins `Ready`
- [x] Create `user-gpu-1` nodegroup (g3.xl) and confirm Magnum marks `CREATE_COMPLETE`
- [x] Confirm kube-dns and cross-node routing; fix Calico data plane by switching IPPool encapsulation from `ipipMode=Always` to `vxlanMode=Always` when service DNS is unreachable from pods
- [x] Regenerate kubeconfig via `openstack coe cluster config` when Magnum API endpoint IP changes

## Hub Configuration
- [x] Create `projects/nairr250532/values/base.yaml` (NAIRR GPU-oriented baseline + static home PVC)
- [x] Create `projects/nairr250532/values/prod.yaml` (main host/auth/TLS)
- [x] Replace placeholder `hub.cookieSecret` and `proxy.secretToken` with real random 64-hex values in `projects/nairr250532/secrets/prod.sops.yaml`

## Storage (Manila/CephFS)
- [x] Create Manila share in OpenStack project `NAIRR250532`
- [x] Populate `projects/nairr250532/storage/ceph/ceph-config.yaml` with real monitors/clusterID
- [x] Populate `projects/nairr250532/storage/ceph/ceph-home-rw-secret.yaml` with real Ceph credentials (encrypted)
- [x] Populate `projects/nairr250532/storage/ceph/ceph-home-rw-pv.yaml` with real `rootPath`
- [x] Populate `projects/nairr250532/storage/ceph/ceph-home-rw-pvc.yaml` (namespace `jhub`)

## GitOps
- [x] Create `gitops/argo/apps/hubs/nairr250532-main.yaml`
- [x] Verify app wiring (`VALUES_1/2/3`, namespace `jhub`, targetRevision `main`)

## Docs and Validation
- [x] Update `config/docs/runbook.md` for nairr250532 main workflow
- [x] Add `config/scripts/smoke-test-main.sh`
- [x] Run render/decrypt validation (`helm template`, `sops -d`)
- [x] Provision Magnum cluster and export working `KUBECONFIG`
- [ ] Verify Argo `Synced/Healthy`, `proxy-public` IP, HTTPS `/hub/`, user spawn + home mount
