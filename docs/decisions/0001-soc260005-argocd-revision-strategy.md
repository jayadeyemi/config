# Decision 0001: SOC260005 Argo CD Revision Strategy

## Status
Accepted (2026-03-09)

## Context
An operational drift occurred in the SOC260005 Argo applications:

- `soc260005-staging` was set to deploy from the `staging` branch.
- `soc260005-prod` was set to deploy from `main`.

This inverted the intended promotion flow and weakened production immutability.

## Decision
For SOC260005 Argo applications:

- Staging must deploy from `main`.
- Production must deploy from immutable release tags only.

Tag format:

```text
soc260005-prod-vYYYY-MM-DDTHHMMZ
```

## Rationale
- `main` is the integration branch for rapid iteration in staging.
- Production must be pinned to an immutable, auditable release point.
- Tag pinning avoids accidental production drift from ongoing `main` changes.

## Implementation Notes
- Argo source-of-truth is in `hubs/gitops`:
  - `argo/apps/hubs/soc260005-staging.yaml`
  - `argo/apps/hubs/soc260005-prod.yaml`
- `soc260005-staging` `spec.source.targetRevision` must be `main`.
- `soc260005-prod` `spec.source.targetRevision` must be the selected release tag.
- Do not use direct manual patches as long-term state; commit the change in GitOps manifests.

## Consequences
- Production promotion now requires an explicit tag creation step.
- Operations must keep release tags and deployment notes synchronized.
- Drift checks should verify both live app specs and GitOps manifests.

## Related
- `docs/runbook.md` section `11) Promotion Model`
- Config work item documenting outage/root-cause: `hubs/config` issue/work item `#1`
