# Troubleshooting: Hub unreachable after Magnum nodegroup changes

> Historical note: this guide documents the March 2026 incident for the retired `NodePort + edge VM (HAProxy)` staging ingress design. The current steady state for `soc260005-staging` uses an OpenStack `LoadBalancer` service. For current-public-path troubleshooting, see `config/docs/troubleshooting-octavia-loadbalancer.md`.

## Symptoms

Typical symptoms after replacing or resizing a Magnum nodegroup:

- `https://staging.soc260005.projects.jetstream-cloud.org` times out or resets
- JupyterHub pods are healthy in Kubernetes, but the public URL is unreachable
- The edge VM or OpenStack load balancer is still forwarding to old node IPs or old NodePorts

## Root cause from the March 2026 incident

The JupyterHub Helm chart intentionally exposed `proxy-public` as a `NodePort` service:

```yaml
proxy:
  service:
    type: NodePort
    nodePorts:
      https: 30588
      http: 32298
```

After the Magnum nodegroup change, the worker node IPs changed, but the external HAProxy edge host still pointed at the old worker IPs:

- old backends: `10.0.0.215`, `10.0.0.208`
- current backends at the time of incident: `10.0.0.35`, `10.0.0.22`, `10.0.0.46`

This made the public endpoint fail even though JupyterHub itself was healthy.

## Step 1: Verify JupyterHub is healthy inside Kubernetes

```bash
kubectl get nodes -o wide
kubectl get pods -n jhub-staging -o wide
kubectl get svc -n jhub-staging
kubectl get endpoints -n jhub-staging
kubectl logs -n jhub-staging deploy/hub --tail=100
kubectl logs -n jhub-staging deploy/proxy --tail=100
kubectl logs -n jhub-staging autohttps-<pod-name> --tail=200
```

Expected:

- `hub`, `proxy`, and `autohttps` are `Running`
- `proxy-public` exists as `NodePort`
- endpoints exist for `hub`, `proxy-http`, `proxy-api`, and `proxy-public`
- hub/proxy logs do not show fatal errors

Check the exact NodePorts in use:

```bash
kubectl describe svc -n jhub-staging proxy-public
kubectl get svc -n jhub-staging proxy-public -o yaml
```

Expected:

- HTTP NodePort is `32298`
- HTTPS NodePort is `30588`

## Step 2: Verify NodePort access from inside the cluster

Run a temporary curl pod:

```bash
kubectl run tmp-shell --rm -it --image=curlimages/curl -- sh
```

From inside the pod:

```sh
curl -I http://10.0.0.35:32298
curl -kI --resolve staging.soc260005.projects.jetstream-cloud.org:30588:10.0.0.35 https://staging.soc260005.projects.jetstream-cloud.org:30588
nc -vz 10.0.0.35 30588
nc -vz 10.0.0.35 32298
```

Expected:

- HTTP returns `308 Permanent Redirect` to HTTPS
- HTTPS with `--resolve` returns an HTTP response from JupyterHub
- `nc` to both NodePorts succeeds

If this works, Kubernetes and JupyterHub are healthy and the issue is outside the cluster.

## Step 3: Verify DNS and external OpenStack resources

Check DNS:

```bash
dig +short staging.soc260005.projects.jetstream-cloud.org
nslookup staging.soc260005.projects.jetstream-cloud.org
```

Inspect Magnum/OpenStack resources:

```bash
openstack coe cluster show soc260005-jhub
openstack coe nodegroup list soc260005-jhub
openstack server list --name soc260005-jhub
openstack floating ip list
openstack loadbalancer list
openstack loadbalancer listener list
```

Useful comparisons:

- Does DNS still point to the intended edge VM or LB?
- Do current worker IPs match the backends used by HAProxy or Octavia?
- Are any load balancer members stuck on old ports or old node IPs?

In the March 2026 incident, the OpenStack LB pools showed stale backend ports that did not match the current service NodePorts:

- stale LB member ports: `30207`, `31711`
- actual service NodePorts: `30588`, `32298`

## Step 4: Verify the edge VM path

For SOC260005 staging, public DNS pointed to an edge VM running HAProxy:

- hostname: `soc260005-staging-edge`
- public IP example: `149.165.169.207`
- fixed IP example: `10.0.0.246`

Check what is listening on the edge host:

```bash
sudo ss -tulpn
sudo systemctl status haproxy
sudo systemctl status nginx
sudo systemctl status apache2
```

Expected:

- HAProxy is listening on `0.0.0.0:80` and `0.0.0.0:443`
- nginx/apache may be absent

Inspect HAProxy backends:

```bash
sudo grep -nE 'frontend|backend|server|30588|32298|10\.0\.0\.' /etc/haproxy/haproxy.cfg
```

Test connectivity from the edge VM to the current worker nodes:

```bash
curl -I http://10.0.0.35:32298
curl -kI --resolve staging.soc260005.projects.jetstream-cloud.org:30588:10.0.0.35 https://staging.soc260005.projects.jetstream-cloud.org:30588
nc -vz 10.0.0.35 30588
nc -vz 10.0.0.35 32298
```

Expected:

- the edge VM can reach the worker NodePorts directly
- if these tests pass but the public URL still fails, the HAProxy backend IPs are likely stale

## Step 5: Update HAProxy backends to current worker IPs

Back up the config:

```bash
sudo cp /etc/haproxy/haproxy.cfg /etc/haproxy/haproxy.cfg.bak
```

Edit `/etc/haproxy/haproxy.cfg` and replace any old worker IPs with the current ones from `kubectl get nodes -o wide`.

A working HAProxy layout should look like this:

```haproxy
global
  log /dev/log local0
  log /dev/log local1 notice
  daemon

defaults
  log global
  mode tcp
  option tcplog
  timeout connect 5s
  timeout client 60s
  timeout server 60s

frontend fe_http
  bind *:80
  default_backend be_http

backend be_http
  mode tcp
  balance roundrobin
  option tcp-check
  server node1 10.0.0.35:32298 check
  server node2 10.0.0.22:32298 check
  server node3 10.0.0.46:32298 check

frontend fe_https
  bind *:443
  default_backend be_https

backend be_https
  mode tcp
  balance roundrobin
  option tcp-check
  server node1 10.0.0.35:30588 check
  server node2 10.0.0.22:30588 check
  server node3 10.0.0.46:30588 check
```

Notes:

- Keep `443` as TCP passthrough so Traefik/autohttps inside the cluster handles TLS for `staging.soc260005.projects.jetstream-cloud.org`
- If a quick recovery is needed, a single known-good backend is enough temporarily:
  - `10.0.0.35:32298` for HTTP
  - `10.0.0.35:30588` for HTTPS
- Update the backend node IPs whenever Magnum replaces workers

Validate and reload:

```bash
sudo haproxy -c -f /etc/haproxy/haproxy.cfg
sudo systemctl reload haproxy
```

## Step 6: Verify recovery

External checks:

```bash
curl -I http://staging.soc260005.projects.jetstream-cloud.org
curl -kI https://staging.soc260005.projects.jetstream-cloud.org
```

Expected:

- HTTP returns `308 Permanent Redirect`
- HTTPS returns an HTTP response from JupyterHub (for `curl -I`, a `405` is acceptable and indicates the request reached JupyterHub successfully)

## Summary checklist

1. Confirm `hub`, `proxy`, and `autohttps` are healthy.
2. Confirm `proxy-public` NodePorts are still `32298` and `30588`.
3. Confirm NodePorts are reachable from inside the cluster.
4. Check DNS, Magnum nodegroups, OpenStack servers, and any stale load balancers.
5. Check the edge VM HAProxy config for old worker IPs.
6. Update HAProxy backends to current worker IPs and current NodePorts.
7. Reload HAProxy and verify the public URL.
