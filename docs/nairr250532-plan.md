# nairr250532 Main Hub Implementation Checklist

## SOPS and Secret Policy
- [x] Update `config/sops/.sops.yaml` to include both enclave AGE recipients
- [x] Re-encrypt existing `soc260005` SOPS files with both recipients
- [x] Create `projects/nairr250532/secrets/prod.sops.yaml` with NAIRR full secret shape
- [x] Create `secrets/openstack/app-cred-nairr250532-openrc.env` (SOPS-encrypted app credential)

## OpenTofu Cluster IaC
- [x] Add `infrastructure/opentofu/magnum/nairr250532/` scaffold
- [x] Configure OpenStack Swift remote state
- [x] Implement cluster + nodegroup resources (`user-cpu`, `user-gpu-1`, `user-gpu-2`)
- [ ] Validate with `tofu validate` and `tofu plan`

## Hub Configuration
- [x] Create `projects/nairr250532/values/base.yaml` (NAIRR GPU-oriented baseline + static home PVC)
- [x] Create `projects/nairr250532/values/prod.yaml` (main host/auth/TLS)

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
- [ ] Verify Argo `Synced/Healthy`, `proxy-public` IP, HTTPS `/hub/`, user spawn + home mount
