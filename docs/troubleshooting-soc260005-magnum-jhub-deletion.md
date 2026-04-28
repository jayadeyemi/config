# Troubleshooting deletion of the SOC260005 Magnum-backed JupyterHub cluster

This note documents a real teardown of the `soc260005-jhub` Magnum cluster and the manual recovery steps required when deletion became stuck.

## Summary

The Magnum cluster deletion stalled even after the JupyterHub applications were removed. The main failure pattern was:

- Argo-managed JupyterHub application resources were still present
- Kubernetes namespaces were stuck in `Terminating`
- JupyterHub `proxy-public` Octavia load balancers remained behind
- the kubeapi Octavia load balancer became wedged in `PENDING_UPDATE`
- Heat stack APIs returned `Internal Error`
- Magnum stayed in `DELETE_IN_PROGRESS` until backend state was manually cleaned up

## What got stuck

### 1. Argo and Kubernetes cleanup

The `jhub-prod` and `jhub-staging` namespaces did not delete cleanly because:

- pods remained on unreachable nodes
- `proxy-public` Services still had the `service.kubernetes.io/load-balancer-cleanup` finalizer

### 2. Application load balancers

The JupyterHub public Octavia load balancers for prod and staging remained after app removal and had to be removed manually.

### 3. Kubeapi load balancer

The Magnum control-plane load balancer became stuck with:

- load balancer `PENDING_UPDATE`
- pool `PENDING_UPDATE`
- a stale member in `PENDING_DELETE`
- a second member in `ERROR`
- stale amphora state, including one amphora record whose Nova VM was already gone

### 4. Heat visibility

Both `openstack stack show` and `openstack stack resource list` returned `Internal Error`, which prevented normal stack-level diagnosis.

## Manual fixes that were required

### Kubernetes-side fixes

1. Remove Argo `Application` definitions for the SOC260005 apps
2. Force-delete pods stuck on dead or unreachable nodes
3. Remove `proxy-public` Service finalizers
4. Force-finalize the `jhub-prod` and `jhub-staging` namespaces

### Application LB cleanup

For the prod and staging JupyterHub `proxy-public` Octavia LBs, manually delete:

1. pool members
2. health monitors
3. listeners
4. pools
5. the load balancers

### Control-plane LB and stale infra cleanup

The following backend artifacts had to be investigated and cleaned up:

- stale old control-plane server
- stale Kubernetes node object
- stale Neutron port for the deleted control-plane node
- stale amphora record
- wedged kubeapi load balancer state

A manual Octavia DB deletion of the kubeapi load balancer record was ultimately needed.

## What to check next time before deletion

Before deleting a Magnum-backed JupyterHub cluster, check the following:

### Argo and JupyterHub

- which Argo `Application` objects still manage the cluster resources
- whether Helm-managed JupyterHub releases are still installed
- whether `jhub-prod` / `jhub-staging` still contain running user pods

### Kubernetes state

- `kubectl get nodes -o wide`
- note any `NotReady` or unreachable nodes
- check whether namespaces are likely to get stuck due to dead nodes

### Octavia state

- inspect `LoadBalancer` Services such as `proxy-public`
- record associated Octavia LB IDs from service annotations
- watch for app LBs that remain after namespace deletion

### Magnum state

- `openstack coe cluster show <cluster>`
- `openstack coe nodegroup list <cluster>`
- if the control plane is already unhealthy, expect manual cleanup

### Control-plane replacement patterns

If `master_count=3` but four control-plane nodes appear, suspect a failed replacement flow:

- identify the stale old control-plane node
- identify the newer replacement node
- confirm which ones are `Ready`

## Recommended deletion order

1. Remove Argo app management if desired
2. Uninstall Helm-managed JupyterHub releases
3. Delete or drain remaining user workloads
4. Delete namespaces cleanly
5. Confirm application load balancers are gone
6. Delete extra nodegroups
7. Delete the Magnum cluster
8. Watch the kubeapi load balancer, control-plane nodes, and nodegroups until fully removed

## Signs that backend intervention may be required

Expect controller-side or DB-side intervention if you see any of the following:

- `openstack stack show` returns `Internal Error`
- kubeapi Octavia LB remains in `PENDING_UPDATE`
- pool members remain stuck in `PENDING_DELETE`
- amphora records remain even though their Nova servers are gone
- Magnum remains in `DELETE_IN_PROGRESS` after all live servers, volumes, and load balancers are gone

## Final outcome in this incident

The cluster was eventually removed successfully after:

- Kubernetes namespace and pod cleanup
- manual removal of application load balancers
- manual cleanup of stale server, node, and port artifacts
- manual Octavia DB cleanup of the kubeapi load balancer

The only remaining resources were the project's default auto-allocated tenant network, subnet, router, and their service ports, which predated the cluster and were not cluster-specific.
