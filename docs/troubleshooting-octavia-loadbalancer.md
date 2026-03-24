# Troubleshooting: SOC260005 OpenStack LoadBalancer / Octavia ingress

This guide documents the current steady state for SOC260005 public ingress after the migration away from the old `NodePort + edge VM` path.

It applies to both hubs:

- staging: `soc260005-staging` / `staging.soc260005.projects.jetstream-cloud.org`
- prod: `soc260005-prod` / `hub.soc260005.projects.jetstream-cloud.org`

## Current steady state

Public ingress should now be:

```text
DNS -> OpenStack Octavia LoadBalancer -> Kubernetes Service proxy-public (LoadBalancer) -> autohttps -> proxy -> hub
```

Expected live state:

### Staging
- hostname: `staging.soc260005.projects.jetstream-cloud.org`
- namespace: `jhub-staging`
- service: `proxy-public`
- service type: `LoadBalancer`
- external IP example: `149.165.154.93`

### Prod
- hostname: `hub.soc260005.projects.jetstream-cloud.org`
- namespace: `jhub-prod`
- service: `proxy-public`
- service type: `LoadBalancer`
- external IP example: `149.165.171.108`

The old staging and prod edge HAProxy VMs are retired and should not be part of the active path.

## Quick health check

### Kubernetes

```bash
kubectl -n jhub-staging get svc proxy-public -o wide
kubectl -n jhub-prod get svc proxy-public -o wide
kubectl -n jhub-staging get pods -o wide
kubectl -n jhub-prod get pods -o wide
kubectl -n argocd get application hub-apps soc260005-staging soc260005-prod
```

Expected:

- each `proxy-public` Service is `LoadBalancer`
- each `EXTERNAL-IP` is populated
- `hub`, `proxy`, and `autohttps` are `Running`
- `hub-apps`, `soc260005-staging`, and `soc260005-prod` are `Synced` and `Healthy`

### DNS

```bash
dig +short staging.soc260005.projects.jetstream-cloud.org
dig +short hub.soc260005.projects.jetstream-cloud.org
```

Expected:

- each DNS record returns the same IP shown as `EXTERNAL-IP` for its `proxy-public` Service

### End-to-end

```bash
curl -I http://staging.soc260005.projects.jetstream-cloud.org
curl -kI https://staging.soc260005.projects.jetstream-cloud.org
curl -I http://hub.soc260005.projects.jetstream-cloud.org
curl -kI https://hub.soc260005.projects.jetstream-cloud.org
```

Expected:

- HTTP returns `308 Permanent Redirect`
- HTTPS returns an application response from JupyterHub (`405` on `curl -I` is acceptable)

## Common failure modes

### 1. Service is `LoadBalancer`, but external IP is missing

Symptoms:

- `kubectl get svc -n <namespace> proxy-public` shows `EXTERNAL-IP <pending>` or empty
- no active public ingress

Check:

```bash
kubectl -n <namespace> describe svc proxy-public
kubectl get events -n <namespace> --sort-by=.lastTimestamp | tail -n 40
openstack loadbalancer list
openstack floating ip list
```

### 2. Service has a load balancer annotation for a non-existent Octavia LB

This happened during migration. A Service can keep a stale annotation pointing to an already deleted Octavia load balancer, which causes repeated errors like:

```text
failed to ensure load balancer: failed to get load balancer <lb-id> ... got 404 ... not found
```

Symptoms:

- `proxy-public` is `LoadBalancer`
- `kubectl get events -n <namespace>` shows repeated `SyncLoadBalancerFailed`
- Service annotations reference a deleted LB
- the current LB is missing or the Service never updates `status.loadBalancer`

### 3. Hub is unhealthy after proxy-public changes

During reconciliation, `hub` may briefly fail if the proxy and hub get out of sync.

Symptoms:

- `hub` pod enters `CrashLoopBackOff`
- `kubectl logs -n <namespace> deploy/hub` shows `HTTP 403: Forbidden` from the proxy API

This was resolved during migration by restarting `proxy` and `hub` after the new LB stabilized.

### 4. Prod is reachable, but Argo is OutOfSync

Prod is pinned to immutable tags. If the live service was patched manually during recovery, `soc260005-prod` may remain reachable while Argo shows `OutOfSync`.

Check:

```bash
kubectl -n argocd get application soc260005-prod -o wide
kubectl -n argocd get application hub-apps -o wide
```

If prod is healthy but `OutOfSync`, create a new immutable config tag and update `gitops/argo/apps/hubs/soc260005-prod.yaml` to that tag instead of leaving a long-lived manual drift.

## Octavia recovery runbook

Use this if the current `LoadBalancer`-based setup breaks.

Set variables for the hub you are repairing:

```bash
NS=jhub-staging
HOST=staging.soc260005.projects.jetstream-cloud.org
# or:
# NS=jhub-prod
# HOST=hub.soc260005.projects.jetstream-cloud.org
```

### Step 1: Confirm service intent and current annotations

```bash
kubectl -n "$NS" get svc proxy-public -o yaml
```

Check:

- `spec.type: LoadBalancer`
- `loadbalancer.openstack.org/load-balancer-id`
- `loadbalancer.openstack.org/load-balancer-address`

If the Service references a non-existent LB ID, continue with Step 2.

### Step 2: Inspect service and OpenStack events

```bash
kubectl -n "$NS" describe svc proxy-public
kubectl get events -n "$NS" --sort-by=.lastTimestamp | tail -n 50
openstack loadbalancer list
openstack floating ip list
```

If events show repeated `SyncLoadBalancerFailed` with `404 not found` for a load balancer ID, the Service annotations are stale.

### Step 3: Clear stale Octavia annotations from the Service

```bash
kubectl -n "$NS" annotate svc proxy-public \
  loadbalancer.openstack.org/load-balancer-address- \
  loadbalancer.openstack.org/load-balancer-id- \
  --overwrite
```

This forces the OpenStack CCM to stop trying to reconcile against the missing LB.

### Step 4: Ensure the Service is still `LoadBalancer`

```bash
kubectl -n "$NS" patch svc proxy-public --type merge -p '{"spec":{"type":"LoadBalancer"}}'
```

Then watch for a new LB to be created:

```bash
watch -n 5 "kubectl -n $NS get svc proxy-public -o wide"
```

and in OpenStack:

```bash
watch -n 5 'openstack loadbalancer list'
```

Expected:

- a new Octavia LB appears for the selected hub
- `EXTERNAL-IP` becomes populated on the Service

### Step 5: Verify the new LB is healthy

When a new LB appears, inspect it:

```bash
openstack loadbalancer list
openstack loadbalancer show <new-lb-id>
openstack floating ip list
```

Expected:

- the LB is `ACTIVE / ONLINE`
- the Service annotations and/or `EXTERNAL-IP` match the new active FIP

### Step 6: If hub is crashlooping after the LB flip, restart proxy and hub

Check pods:

```bash
kubectl -n "$NS" get pods -o wide
kubectl -n "$NS" logs deploy/hub --tail=120
```

If hub logs show proxy API `HTTP 403: Forbidden`, restart both deployments:

```bash
kubectl -n "$NS" rollout restart deploy/proxy deploy/hub
kubectl -n "$NS" rollout status deploy/proxy --timeout=180s
kubectl -n "$NS" rollout status deploy/hub --timeout=180s
```

Expected:

- `proxy` rollout succeeds
- `hub` rollout succeeds
- both pods return to `Running`

### Step 7: Update DNS if the floating IP changed

Check DNS:

```bash
dig +short "$HOST"
```

If the new Octavia LB uses a different floating IP than DNS, update the record:

```bash
openstack zone list --fit-width
openstack recordset list soc260005.projects.jetstream-cloud.org. --fit-width
openstack recordset set --record <new-fip> <zone-id> <recordset-id>
```

Verify propagation:

```bash
dig +short "$HOST"
```

Expected:

- DNS now points to the active LB FIP

### Step 8: Final validation

```bash
kubectl -n "$NS" get svc proxy-public -o wide
kubectl -n argocd get application hub-apps soc260005-staging soc260005-prod
curl -I "http://$HOST"
curl -kI "https://$HOST"
```

Expected:

- `proxy-public` remains `LoadBalancer`
- Argo apps are `Synced` and `Healthy`
- HTTP returns `308`
- HTTPS returns a valid JupyterHub response

## Cleanup after an Octavia incident

If reconciliation created stale transient LBs or floating IPs, clean up only after confirming the active Service path.

Helpful commands:

```bash
kubectl -n "$NS" get svc proxy-public -o yaml | grep -E 'load-balancer-id|load-balancer-address'
openstack loadbalancer list
openstack floating ip list
```

Delete only resources that are not referenced by the current live Service.

## Summary checklist

1. Confirm `proxy-public` is `LoadBalancer`.
2. Compare service annotations to actual Octavia state.
3. If the service references a deleted LB, remove the stale load balancer annotations.
4. Patch the service back to `LoadBalancer` if needed.
5. Wait for a fresh Octavia LB and FIP.
6. Restart `proxy` and `hub` if hub crashes with proxy API `403` errors.
7. Update DNS if the FIP changed.
8. Validate `308` on HTTP and a JupyterHub response on HTTPS.
