# Optional addon overlays

CephFS, S3 CSI, and GPU/MIG overlays are intentionally absent until a release
compatible with Kubernetes 1.34 is recorded with pinned manifests or image
digests. A binding cannot select a default version, and the fleet validator
rejects an active optional addon without a reviewed version.

When added, these overlays are rendered by a CSOC Argo Application into the
spoke's `<cluster>-platform` registration. Do not add CAPI addon resources or a
spoke-local Argo installation.
