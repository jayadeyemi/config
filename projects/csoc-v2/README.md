# CSOC v2 service configuration

This directory is the minimal, pinned configuration surface consumed by the
second-generation service RGDs. KRO owns management-side infrastructure and
Argo control objects; this fork owns detailed Helm values, image digests,
notebook profiles, encrypted values, and spoke-only foundation/storage/addon
manifests. `foundation/` defines the two Cinder StorageClasses delivered by
the central foundation Application.

Every Argo Application must select this repository by a 40-character commit.
The CMP reads only an explicitly named subdirectory, never downloads at render
time, and decrypts only `*.sops.yaml` files into a memory-backed directory.

The first staging sequence is `smoke`, `jupyterhub`, then `monitoring`.
Registry cache is rendered and validated but is not activated. Binder,
GPU/MIG, S3, CephFS, and Outpost remain fail-closed until their artifacts,
renderers, and live acceptance exist.
