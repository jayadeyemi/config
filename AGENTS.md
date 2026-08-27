# Hubs Config Repo Notes

## CSOC fork adaptation

This fork is an upstream reference and application-configuration source. Keep
the GitLab `origin` remote and GitHub fork remote; never rewrite upstream
history. Adapt applications on CSOC feature branches with the upstream commit
recorded in the change.

- Extract application configuration from provider lifecycle assumptions and
  package it for direct deployment into a spoke Kubernetes cluster.
- Start with a minimal dev overlay, pinned images/charts, one replica where
  safe, small requests/limits, and a dedicated Cinder StorageClass/PVC only
  when the application requires persistence.
- Do not read, copy, commit, print, or mount material under `secrets/` during
  adaptation. Replace secret dependencies with documented external secret
  contracts and test fixtures containing no credentials.
- Preserve data migrations, upgrade ordering, backward-compatible values, and
  rollback instructions. Never use a Helm/Kustomize change to delete a PVC.

## Scope
- Repo: `config`
- Project: `nairr250532` main hub first, staging later.

## Canonical Docs
- Runbook: `docs/runbook.md` (section `12) NAIRR250532 Main Hub (OpenTofu + ArgoCD)`).
- Plan tracker: `docs/nairr250532-plan.md`.

## Provisioning and Cluster Notes
- Magnum template `kubernetes-1-33-jammy` is CAPI-based. Use CAPI/Magnum status and kubeconfig checks, not Heat workflow assumptions.
- Use `auto_allocated_network` unless there is a clear reason to provision a dedicated network.
- Set these labels explicitly in `terraform.tfvars`:
  - `kube_dashboard_enabled = "false"`
  - `monitoring_enabled = "false"`
- If Terraform/OpenTofu changes multiple nodegroups in one run, use:
  - `terraform apply -parallelism=1`
- Once one control-plane node and one worker node are up, validate kubeconfig/API early:
  - `openstack coe cluster config --dir <tmpdir> nairr250532-jhub`
  - `KUBECONFIG=<tmpdir>/config kubectl get nodes -o wide`

## Kubeconfig and DNS Recovery
- Magnum API endpoint IP can change during cluster updates. If `kubectl` suddenly fails, regenerate kubeconfig with `openstack coe cluster config`.
- If pods show DNS failures (`no servers could be reached`) and cross-node pod routing is missing, switch Calico IPPool encapsulation:
  - from `ipipMode: Always`
  - to `vxlanMode: Always`
  - then restart `ds/calico-node` in `calico-system`.

## Secrets
- Encrypt with the same two AGE recipients used in `~/dev/enclaves`.
- For `projects/nairr250532/secrets/prod.sops.yaml`:
  - `hub.cookieSecret` must be a valid even-length hex string (recommend 64 hex chars).
  - `proxy.secretToken` should be a real random secret (recommend 64 hex chars).
  - OAuth credentials must not be `REPLACE_*` placeholders.

## Git Cadence
- Commit and push regularly during active operations so recovery instructions and code stay current in GitLab.
- After pushing a task branch, automatically open a Merge Request to `main` unless the user explicitly says not to.

## Merge Request And Code Review Guidelines
- Review rendered GitLab Markdown for MR descriptions, comments, and plan files, not only raw Markdown.
- Use full URLs for cross-project GitLab MRs, issues, and work items. Bare refs like `!17` resolve in the current project and can silently point to the wrong MR.
- Treat placeholders as review findings when the repo already has a pinned value. Replace examples like `--version <version>` with the actual chart or image version from the source file.
- Check code blocks and validation commands as executable operator instructions. Make temp files and command inputs explicit when a later command consumes rendered output.
- Record how a review finding was found when it teaches a repeatable check for future reviewers.
