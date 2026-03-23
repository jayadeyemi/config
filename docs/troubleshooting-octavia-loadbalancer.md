# Troubleshooting: SOC260005 staging OpenStack LoadBalancer / Octavia ingress

This guide documents the current steady state for `soc260005-staging` after the migration away from the old `NodePort + edge VM` ingress path.

## Current steady state

Public ingress for staging should now be:

```text
DNS -> OpenStack Octavia LoadBalancer -> Kubernetes Service proxy-public (LoadBalancer) -> autohttps -> proxy -> hub
```

Expected live state:

- hostname: `staging.soc260005.projects.jetstream-cloud.org`
- namespace: `jhub-staging`
- service: `proxy-public`
- service type: `LoadBalancer`
- current external IP example: `149.165.154.93`
- current service ports:
  - `443 -> 30588`
  - `80 -> 32298`

The old `soc260005-staging-edge` HAProxy VM is retired and should not be part of the active path.

## Quick health check

### Kubernetes

```bash
kubectl -n jhub-staging get svc proxy-public -o wide
kubectl -n jhub-staging get pods -o wide
kubectl -n argocd get application hub-apps soc260005-staging
```

Expected:

- `proxy-public` is `LoadBalancer`
- `EXTERNAL-IP` is populated
- `hub`, `proxy`, and `autohttps` are `Running`
- `hub-apps` and `soc260005-staging` are `Synced` and `Healthy`

### DNS

```bash
dig +short staging.soc260005.projects.jetstream-cloud.org
```

Expected:

- DNS returns the same IP shown as `EXTERNAL-IP` for `proxy-public`

### End-to-end

```bash
curl -I http://staging.soc260005.projects.jetstream-cloud.org
curl -kI https://staging.soc260005.projects.jetstream-cloud.org
```

Expected:

- HTTP returns `308 Permanent Redirect`
- HTTPS returns an application response from JupyterHub (`405` on `curl -I` is acceptable)

## Common failure modes

### 1. Service is `LoadBalancer`, but external IP is missing

Symptoms:

- `kubectl get svc -n jhub-staging proxy-public` shows `EXTERNAL-IP <pending>` or empty
- no active public ingress

Check:

```bash
kubectl -n jhub-staging describe svc proxy-public
kubectl get events -n jhub-staging --sort-by=.lastTimestamp | tail -n 40
openstack loadbalancer list
openstack floating ip list
```

### 2. Service has a load balancer annotation for a non-existent Octavia LB

This happened during the migration. The service kept a stale annotation pointing to an already deleted Octavia load balancer, which caused repeated errors like:

```text
failed to ensure load balancer: failed to get load balancer <lb-id> ... got 404 ... not found
```

Symptoms:

- `proxy-public` is `LoadBalancer`
- `kubectl get events -n jhub-staging` shows repeated `SyncLoadBalancerFailed`
- service annotations reference a deleted LB
- the current LB is missing or the service never updates `status.loadBalancer`

### 3. Hub is unhealthy after proxy-public changes

During reconciliation, `hub` may briefly fail if the proxy and hub get out of sync.

Symptoms:

- `hub` pod enters `CrashLoopBackOff`
- `kubectl logs deploy/hub` shows `HTTP 403: Forbidden` from the proxy API

This was resolved during the migration by restarting `proxy` and `hub` after the new LB stabilized.

## Octavia recovery runbook

Use this if the current `LoadBalancer`-based setup breaks.

### Step 1: Confirm service intent and current annotations

```bash
kubectl -n jhub-staging get svc proxy-public -o yaml
```

Check:

- `spec.type: LoadBalancer`
- `loadbalancer.openstack.org/load-balancer-id`
- `loadbalancer.openstack.org/load-balancer-address`

If the service references a non-existent LB ID, continue with Step 2.

### Step 2: Inspect service and OpenStack events

```bash
kubectl -n jhub-staging describe svc proxy-public
kubectl get events -n jhub-staging --sort-by=.lastTimestamp | tail -n 50
openstack loadbalancer list
openstack floating ip list
```

If events show repeated `SyncLoadBalancerFailed` with `404 not found` for a load balancer ID, the service annotations are stale.

### Step 3: Clear stale Octavia annotations from the Service

```bash
kubectl -n jhub-staging annotate svc proxy-public \
  loadbalancer.openstack.org/load-balancer-address- \
  loadbalancer.openstack.org/load-balancer-id- \
  --overwrite
```

This forces the OpenStack CCM to stop trying to reconcile against the missing LB.

### Step 4: Ensure the service is still `LoadBalancer`

```bash
kubectl -n jhub-staging patch svc proxy-public --type merge -p '{"spec":{"type":"LoadBalancer"}}'
```

Then watch for a new LB to be created:

```bash
watch -n 5 'kubectl -n jhub-staging get svc proxy-public -o wide'
```

and in OpenStack:

```bash
watch -n 5 'openstack loadbalancer list'
```

Expected:

- a new Octavia LB appears for `jhub-staging proxy-public`
- `EXTERNAL-IP` becomes populated on the service

### Step 5: Verify the new LB is healthy

When a new LB appears, inspect it:

```bash
openstack loadbalancer list
openstack loadbalancer show <new-lb-id>
openstack floating ip list
```

Expected:

- the LB is `ACTIVE / ONLINE`
- the service annotations and/or `EXTERNAL-IP` match the new active FIP

### Step 6: If hub is crashlooping after the LB flip, restart proxy and hub

Check pods:

```bash
kubectl -n jhub-staging get pods -o wide
kubectl -n jhub-staging logs deploy/hub --tail=120
```

If hub logs show proxy API `HTTP 403: Forbidden`, restart both deployments:

```bash
kubectl -n jhub-staging rollout restart deploy/proxy deploy/hub
kubectl -n jhub-staging rollout status deploy/proxy --timeout=180s
kubectl -n jhub-staging rollout status deploy/hub --timeout=180s
```

Expected:

- `proxy` rollout succeeds
- `hub` rollout succeeds
- both pods return to `Running`

### Step 7: Update DNS if the new floating IP changed

Check DNS:

```bash
dig +short staging.soc260005.projects.jetstream-cloud.org
```

If the new Octavia LB uses a different floating IP than DNS, update the record:

```bash
openstack zone list --fit-width
openstack recordset list soc260005.projects.jetstream-cloud.org. --fit-width
openstack recordset set --record <new-fip> <zone-id> <recordset-id>
```

Verify propagation:

```bash
dig +short staging.soc260005.projects.jetstream-cloud.org
```

Expected:

- DNS now points to the active LB FIP

### Step 8: Final validation

```bash
kubectl -n jhub-staging get svc proxy-public -o wide
kubectl -n argocd get application hub-apps soc260005-staging
curl -I http://staging.soc260005.projects.jetstream-cloud.org
curl -kI https://staging.soc260005.projects.jetstream-cloud.org
```

Expected:

- `proxy-public` remains `LoadBalancer`
- Argo apps are `Synced` and `Healthy`
- HTTP returns `308`
- HTTPS returns a valid JupyterHub response

## Cleanup after an Octavia incident

If reconciliation created stale transient LBs or floating IPs, clean up only after confirming the active service path.

Helpful commands:

```bash
kubectl -n jhub-staging get svc proxy-public -o yaml | grep -E 'load-balancer-id|load-balancer-address'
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
