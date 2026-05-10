# Community Hub Test Image Building

These manifests add the `hub-test` image-building path.

## Resources

- `registry-community-build`: private in-cluster registry for built images.
- `registry-community-build-ca`: CA ConfigMap mounted into BinderHub and Docker-in-Docker.
- `registry-community-build-trust`: DaemonSet that installs the registry CA into node containerd trust.
- `binderhub`: JupyterHub service endpoint for Git repository image builds.
- `docker-api`: privileged Docker-in-Docker DaemonSet used by BinderHub build pods.

## Node Placement

- Build pods run on `capi.stackhpc.com/node-group=default-worker`.
- `docker-api` runs on `capi.stackhpc.com/node-group=default-worker`.
- `registry-community-build-trust` runs on `capi.stackhpc.com/node-group=user-cpu`.
- Single-user pods still run on `capi.stackhpc.com/node-group=user-cpu`.

The trust DaemonSet restarts containerd only when it changes `/etc/hosts`,
the registry CA file, or `hosts.toml`.

## Apply Order

```bash
kubectl --kubeconfig <community-kubeconfig> apply -f projects/community/build/registry-namespace.yaml
sops -d projects/community/secrets/registry-community-build-rgw.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
sops -d projects/community/secrets/registry-community-build-http.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
sops -d projects/community/secrets/registry-community-build-htpasswd.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
sops -d projects/community/secrets/registry-community-build-tls.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
kubectl --kubeconfig <community-kubeconfig> apply -f projects/community/build/registry-community-build.yaml
kubectl --kubeconfig <community-kubeconfig> apply -f projects/community/build/registry-community-build-trust-daemonset.yaml
kubectl --kubeconfig <community-kubeconfig> apply -f projects/community/build/registry-community-build-ca-configmap.yaml
sops -d projects/community/secrets/registry-community-build-pull.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
sops -d projects/community/secrets/binderhub-build-pods-docker-config.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
sops -d projects/community/secrets/binderhub-hub-api-token.sops.yaml | kubectl --kubeconfig <community-kubeconfig> apply -f -
kubectl --kubeconfig <community-kubeconfig> apply -f projects/community/build/binderhub-service.yaml
```

Then decrypt `projects/community/secrets/binderhub-hub-service-token.values.sops.yaml`
into a temp file and include it in the `community-jhub-test` Helm upgrade.
