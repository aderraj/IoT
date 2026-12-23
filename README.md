# Inception-of-Things (IoT)

System administration project introducing **Vagrant**, **K3s**, **Traefik Ingress**, **K3d**, **Argo CD**, and **local GitLab** (bonus) according to the IoT v4.1 specification.

| Part | Stack | Topology | Network / Access |
|---|---|---|---|
| **Part 1 (`p1`)** | Vagrant (`libvirt`) + K3s | 2 VMs: `aderrajS` (server), `aderrajSW` (agent) | `192.168.56.110`, `192.168.56.111` |
| **Part 2 (`p2`)** | Vagrant (`libvirt`) + K3s + Traefik | 1 VM: `aderrajS` running 3 apps (`app2`: 3 replicas) | `http://192.168.56.110` (`Host` routing) |
| **Part 3 (`p3`)** | Docker + K3d + Argo CD | 1 K3d cluster `iot` (`argocd` + `dev` namespaces) | `http://localhost:8888`, Argo CD via port-forward `8080:443` |
| **Bonus (`bonus`)** | K3d + Argo CD + GitLab CE | Adds `gitlab` namespace (15 GiB PVC) to `iot` | `http://localhost:8888`, GitLab via port-forward `8090:80` |

---

## Overall Architecture

```mermaid
flowchart LR
    subgraph P1["Part 1: K3s + Vagrant"]
        P1S["aderrajS (Server)\n192.168.56.110"]
        P1W["aderrajSW (Agent)\n192.168.56.111"]
        P1S <-->|"6443/tcp & 8472/udp"| P1W
    end

    subgraph P2["Part 2: K3s + Ingress"]
        P2T["Traefik Ingress\n192.168.56.110:80"]
        P2A1["app1 (1 replica)"]
        P2A2["app2 (3 replicas)"]
        P2A3["app3 default (1 replica)"]
        P2T --> P2A1
        P2T --> P2A2
        P2T --> P2A3
    end

    subgraph P3["Part 3: K3d + Argo CD"]
        GH["GitHub\nRedaa0/rmoutaou-iot"]
        ARGO3["Argo CD (argocd ns)"]
        DEV3["playground (dev ns)\nlocalhost:8888"]
        GH -->|"sync"| ARGO3 --> DEV3
    end

    subgraph B["Bonus: Local GitLab"]
        GL["GitLab CE (gitlab ns)\n15 GiB PVC"]
        ARGOB["Argo CD (argocd ns)"]
        DEVB["playground (dev ns)\nlocalhost:8888"]
        GL -->|"internal sync"| ARGOB --> DEVB
    end

    P1 --> P2 --> P3 --> B
```

> `p1` and `p2` both bind `192.168.56.110`, so the `Makefile` automatically halts the conflicting Vagrant environment before starting the other.

---

## Repository Structure

```text
.
├── Makefile
├── README.md
├── scripts/
│   └── install-deps.sh          # Idempotent Debian/Ubuntu dependency installer
├── p1/
│   ├── Vagrantfile              # aderrajS + aderrajSW (almalinux/10)
│   ├── confs/.gitkeep
│   └── scripts/
│       ├── server.sh            # K3s controller setup
│       └── worker.sh            # K3s agent setup (parallel pre-download)
├── p2/
│   ├── Vagrantfile              # aderrajS (almalinux/10, file provisioner)
│   ├── confs/
│   │   ├── app1.yaml            # Deployment (1 replica) + ClusterIP Service
│   │   ├── app2.yaml            # Deployment (3 replicas) + ClusterIP Service
│   │   ├── app3.yaml            # Deployment (1 replica) + ClusterIP Service
│   │   └── ingress.yaml         # Traefik Ingress (app1.com, app2.com, default)
│   └── scripts/
│       └── server.sh            # K3s server + apply manifests + wait rollouts
├── p3/
│   ├── README.md
│   ├── confs/
│   │   ├── namespaces.yaml      # argocd + dev namespaces
│   │   ├── argocd-application.yaml
│   │   └── app/
│   │       ├── deployment.yaml  # Reference playground Deployment (v1)
│   │       └── service.yaml     # NodePort 30088
│   └── scripts/
│       └── setup.sh             # K3d cluster + Argo CD v3.6.7 bootstrap
└── bonus/
    ├── README.md
    ├── confs/
    │   ├── gitlab.yaml          # gitlab ns, 15 GiB PVC, Service, GitLab CE
    │   └── argocd-application.yaml  # Points Argo CD to internal GitLab Service
    └── scripts/
        ├── setup.sh             # Deploys GitLab, seeds repo, switches Argo CD
        └── seed.sh              # Runs inside GitLab to create/seed repo
```

---

## Prerequisites & Installation

Install every required tool for `p1`, `p2`, `p3`, and `bonus` on Debian/Ubuntu with:

```bash
make deps
```

[scripts/install-deps.sh](scripts/install-deps.sh) is idempotent (skips already-installed tools) and installs:

- **Base utilities**: `curl`, `ca-certificates`, `gnupg`, `tar`, `git`, `make`
- **Virtualization (`p1` & `p2`)**: `qemu-system-x86` (or `qemu-system-arm` on `arm64`), `libvirt-daemon-system`, `libvirt-clients`, `bridge-utils`, `dnsmasq-base`, `vagrant`, and the `vagrant-libvirt` plugin
- **Containers & Kubernetes (`p3` & `bonus`)**: Docker Engine, `k3d`, and `kubectl`
- **Groups**: Adds `$USER` to `libvirt`, `kvm`, and `docker` (log out and back in, or run `newgrp docker`, for new group memberships to apply)
- **Self-healing & fast**: Repairs an empty/missing Kubernetes APT keyring automatically, uses `--no-install-recommends`, downloads `k3d` and `kubectl` in parallel with retries, and switches to the rootful Docker context if accessible

---

## Makefile Reference

Run `make` (or `make help`) to display the summary.

| Command | Action |
|---|---|
| `make deps` | Install all required dependencies via `scripts/install-deps.sh` |
| `make p1` | Halt `p2` if running, boot `p1` VMs in parallel, display `kubectl get nodes -o wide` |
| `make p2` | Halt `p1` if running, boot `p2` VM, test `app1.com`, `app2.com`, and default routing |
| `make p3` | Create/reuse K3d cluster `iot`, install Argo CD, sync app from GitHub |
| `make bonus` | Ensure `p3` cluster exists, deploy local GitLab CE, seed repo, switch Argo CD to GitLab |
| `make status` | Print status of `p1`, `p2`, and `p3`/`bonus` (`k3d` + `argocd` + `dev` + `gitlab`) |
| `make stop-p1` / `stop-p2` / `stop-p3` / `stop-bonus` | Stop/pause a single part (halts VMs, stops `iot` cluster, or scales GitLab to `0` keeping PVC) |
| `make clean-p1` / `clean-p2` / `clean-p3` / `clean-bonus` | Destroy a single part (`clean-bonus` removes `gitlab` and restores Argo CD to GitHub) |
| `make clean` | Stop all parts (preserves VM disks and K3d cluster) |
| `make fclean` | Destroy `p1` & `p2` VMs and delete the `iot` K3d cluster |
| `make re [PART=p1\|p2\|p3\|bonus]` | Run `clean-$(PART)`, then bring up `PART` (defaults to `p1`) |

---

## Part 1: K3s and Vagrant (`p1`)

Sets up a two-node K3s cluster using `almalinux/10` with an official `config.vm.box_url` (`https://vagrant.almalinux.org/almalinux/10`) so it does not depend on the HashiCorp registry.

### Architecture

```mermaid
flowchart LR
    Host["Host Machine\nvagrant ssh / libvirt"]

    subgraph Net["Private Network (192.168.56.0/24)"]
        S["aderrajS (1 CPU, 2048 MB)\n192.168.56.110\nK3s Server (control-plane)\nkubectl"]
        W["aderrajSW (1 CPU, 512 MB)\n192.168.56.111\nK3s Agent (worker)"]
        S <-->|"API 6443/tcp\nFlannel VXLAN 8472/udp\nKubelet 10250/tcp"| W
    end

    Host -->|"SSH (no password)"| S
    Host -->|"SSH (no password)"| W
```

### Key Details & Optimizations

- **Parallel boot & provisioning**: `make p1` runs `vagrant up --parallel`. `p1/scripts/worker.sh` downloads and configures K3s with `INSTALL_K3S_SKIP_ENABLE=true INSTALL_K3S_SKIP_START=true` while `aderrajS` installs and boots the server, overlapping both downloads.
- **Minimal K3s footprint**: Disables `traefik`, `servicelb`, `local-storage`, and `metrics-server` (not needed in Part 1).
- **AlmaLinux 10 networking fix**: Loads `br_netfilter` (installing `kernel-modules-extra` with `--setopt=install_weak_deps=False` only if missing) and persists `net.ipv4.ip_forward = 1` and `net.bridge.bridge-nf-call-iptables = 1` so CoreDNS and ClusterIP routing work on first boot.
- **Libvirt tuning**: `cpu_mode = "host-passthrough"`, `graphics_type = "none"`, `disk_driver :cache => "writeback", :discard => "unmap"`, `box_check_update = false`, and `/vagrant` synced folder disabled.
- **Idempotency & fast installs**: Both scripts skip reinstalling K3s if already present, batch `firewall-cmd` rules into a single call when `firewalld` is active, use `dnf` with `max_parallel_downloads=10` and `install_weak_deps=False`, and retry `curl` downloads.

### Run & Verify

```bash
make p1
cd p1 && vagrant ssh aderrajS -c "kubectl get nodes -o wide"
cd p1 && vagrant ssh aderrajSW -c "hostname && ip -4 addr show eth1"
```

Expected: both `aderrajs` (`192.168.56.110`, `control-plane`) and `aderrajsw` (`192.168.56.111`) report `Ready`.

---

## Part 2: K3s and Three Simple Applications (`p2`)

Runs a single `almalinux/10` VM (`aderrajS`, `2 CPUs`, `2048 MB`, `192.168.56.110`) with K3s server mode, Traefik Ingress, and three `nginx:alpine` applications routed by HTTP `Host` header.

### Architecture

```mermaid
flowchart TD
    Client["Client / Browser\nhttp://192.168.56.110"]
    LB["ServiceLB + Traefik Ingress\n(ingressClassName: traefik)"]

    SVC1["app1-svc (ClusterIP :80)"]
    SVC2["app2-svc (ClusterIP :80)"]
    SVC3["app3-svc (ClusterIP :80)"]

    A1["app1 Pod\n(1 replica)"]
    A2a["app2 Pod 1"]
    A2b["app2 Pod 2"]
    A2c["app2 Pod 3"]
    A3["app3 Pod\n(1 replica)"]

    Client --> LB
    LB -->|"Host: app1.com"| SVC1 --> A1
    LB -->|"Host: app2.com"| SVC2
    SVC2 --> A2a
    SVC2 --> A2b
    SVC2 --> A2c
    LB -->|"default (any other Host)"| SVC3 --> A3
```

### Key Details & Optimizations

- **Fast manifest sync**: Uses Vagrant's `file` provisioner (`confs/` → `/tmp/confs` with `privileged: false` cleanup) instead of NFS/9p, avoiding host `sudo` prompts and extra guest packages.
- **Image caching & limits**: All Deployments set `imagePullPolicy: IfNotPresent` and lightweight resource bounds (`10m` CPU / `16Mi` request, `64Mi` limit) to keep RAM usage predictable inside the 2 GB VM.
- **Lean server**: Disables `local-storage` and `metrics-server` while keeping `traefik` and `servicelb` enabled.
- **Ready on exit**: `p2/scripts/server.sh` waits for `app1`, `app2`, `app3`, and `kube-system/traefik` rollouts **in parallel** before finishing.

### Run & Verify

```bash
make p2
curl -H "Host: app1.com" http://192.168.56.110
curl -H "Host: app2.com" http://192.168.56.110   # repeat to see load balancing across 3 pods
curl http://192.168.56.110                      # defaults to app3
```

---

## Part 3: K3d and Argo CD (`p3`)

Runs K3s inside Docker using **K3d** (no Vagrant) with two namespaces — `argocd` and `dev` — implementing GitOps continuous deployment from the public repository [`Redaa0/rmoutaou-iot`](https://github.com/Redaa0/rmoutaou-iot).

### Architecture

```mermaid
flowchart LR
    subgraph External["External Services"]
        GH["GitHub (main)\nRedaa0/rmoutaou-iot"]
        DH["Docker Hub\nwil42/playground"]
    end

    subgraph K3D["K3d Cluster: iot"]
        LB["k3d-iot-serverlb\n8888 -> 30088"]
        subgraph NS_ARGO["Namespace: argocd"]
            ARGO["Argo CD v3.6.7\n(automated, prune, selfHeal)"]
        end
        subgraph NS_DEV["Namespace: dev"]
            APP["Deployment: playground\nService: NodePort 30088"]
        end
        ARGO -->|"sync manifests"| APP
        LB --> APP
    end

    Host["Host Machine\nlocalhost:8888 / :8080"]
    GH -->|"poll"| ARGO
    DH -.->|"pull image"| APP
    Host -->|"HTTP :8888"| LB
    Host -.->|"port-forward 8080:443"| ARGO
```

### GitOps Update Flow (`v1` → `v2`)

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub (main)
    participant Argo as Argo CD (argocd)
    participant K8s as playground (dev)

    Dev->>GH: Change wil42/playground:v1 to v2 and push
    Argo->>GH: Poll repository
    GH-->>Argo: New commit detected
    Argo->>K8s: Apply updated Deployment (auto-sync)
    K8s->>K8s: Roll out v2 pod
    Dev->>K8s: curl http://localhost:8888
    K8s-->>Dev: {"status":"ok", "message": "v2"}
```

### Key Optimizations

- **Lean K3d cluster**: Disables unused `traefik` and `metrics-server` (`--k3s-arg "--disable=traefik,metrics-server@server:0"`), saving RAM and startup time since `p3` uses NodePort `30088` directly (keeps `local-storage` enabled for `bonus`).
- **Idempotent & fail-fast**: Reuses an existing `iot` cluster and Argo CD install on re-runs, downloads the Argo CD manifest with `--compressed --retry 3`, and fails immediately with a clear fix if rootless Docker lacks `cpuset` delegation instead of hanging for 10 minutes.

### Run & Access Argo CD

```bash
make p3
curl http://localhost:8888
```

Forward the Argo CD UI (it is a `ClusterIP` service on ports `80`/`443`):

```bash
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Open `https://localhost:8080`, accept the self-signed certificate, and log in with username `admin` and:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

See [p3/README.md](p3/README.md) for full `v1` → `v2` demonstration details. Note that the remote GitHub repository `Redaa0/rmoutaou-iot` determines which tag Argo CD deploys initially (`v2` if `main` currently specifies `v2`).

---

## Bonus: Local GitLab + Argo CD (`bonus`)

Extends Part 3 by running **GitLab CE (`gitlab/gitlab-ce:latest`)** inside the `iot` K3d cluster in a dedicated `gitlab` namespace with a **15 GiB** persistent volume, then repointing Argo CD from GitHub to the internal GitLab service.

> Recommended host resources for GitLab CE: **4 CPUs, 12 GB RAM, 25 GB free disk**. First startup can take several minutes.

### Architecture

```mermaid
flowchart LR
    subgraph K3D["K3d Cluster: iot"]
        subgraph NS_GL["Namespace: gitlab"]
            GL["GitLab CE\n(gitlab.gitlab.svc.cluster.local:80)"]
            PVC["PVC: gitlab (15 GiB)"]
            GL --- PVC
        end
        subgraph NS_ARGO["Namespace: argocd"]
            ARGO["Argo CD\nApplication: playground"]
        end
        subgraph NS_DEV["Namespace: dev"]
            APP["playground\nNodePort 30088"]
        end
        LB["k3d-iot-serverlb\n8888 -> 30088"]

        GL -->|"internal HTTP sync"| ARGO
        ARGO -->|"deploy"| APP
        LB --> APP
    end

    Host["Host Machine"]
    Host -->|"HTTP :8888"| LB
    Host -.->|"port-forward 8090:80"| GL
    Host -.->|"port-forward 8080:443"| ARGO
```

### Resource Optimizations

`bonus/confs/gitlab.yaml` sets `imagePullPolicy: IfNotPresent` (avoids re-checking a large image on restarts) and disables unused Omnibus services (`prometheus_monitoring`, `alertmanager`, `node_exporter`, `redis_exporter`, `postgres_exporter`, `gitlab_exporter`, `registry`, `gitlab_kas`, `gitlab_pages`) with tuned Puma/Sidekiq concurrency to cut RAM usage and first-boot time.

### How `bonus/scripts/setup.sh` Works

1. Runs `p3/scripts/setup.sh` if the `iot` cluster does not exist yet.
2. Applies `bonus/confs/gitlab.yaml` (`gitlab` namespace, PVC, Service, Deployment) and waits for readiness.
3. Pipes `p3/confs/app/{deployment,service}.yaml` into [bonus/scripts/seed.sh](bonus/scripts/seed.sh) inside the GitLab container, which uses a temporary API token to create `root/rmoutaou-iot` (public), commit the manifests to `main`, and revoke the token on exit.
4. Applies `bonus/confs/argocd-application.yaml`, triggers a hard refresh, and waits for Argo CD to sync the exact GitLab commit SHA and reach `Synced` / `Healthy`.

### Run & Access GitLab

```bash
make bonus
kubectl --context=k3d-iot -n gitlab exec deploy/gitlab -- cat /etc/gitlab/initial_root_password
kubectl --context=k3d-iot -n gitlab port-forward svc/gitlab 8090:80
```

Open `http://localhost:8090/root/rmoutaou-iot`, sign in as `root`, edit `deployment.yaml` (`v1` → `v2`), commit to `main`, and verify with `curl http://localhost:8888`. To switch Argo CD back to GitHub:

```bash
kubectl --context=k3d-iot apply -f p3/confs/argocd-application.yaml
```

See [bonus/README.md](bonus/README.md) for full details.

---

## Troubleshooting

### `k3d cluster create` hangs & logs `Error: failed to find cpuset cgroup (v2)`
Your active Docker context is `rootless` without `cpuset` delegated in cgroup v2. Choose one permanent fix:

- **Rootful Docker (simplest)**:
  ```bash
  sudo usermod -aG docker "$USER"
  docker context use default
  # Log out/in (or run `newgrp docker`), then:
  k3d cluster delete iot
  make p3
  ```
- **Rootless Docker with `cpuset` delegation**:
  ```bash
  sudo mkdir -p /etc/systemd/system/user@.service.d
  printf '[Service]\nDelegate=cpu cpuset io memory pids\n' | sudo tee /etc/systemd/system/user@.service.d/delegate.conf
  sudo systemctl daemon-reload
  # Log out/in (or reboot), then:
  k3d cluster delete iot
  make p3
  ```

### `p1` CoreDNS stuck at `0/1` on AlmaLinux 10
AlmaLinux 10 omits `br_netfilter` unless `kernel-modules-extra` is installed. Both `p1` and `p2` scripts handle this automatically before K3s starts. If you hit it on an older VM, run `cd p1 && vagrant provision` and `vagrant ssh aderrajS -c 'sudo systemctl restart k3s'`.

### `p1` / `p2` IP or memory conflict
Both parts use `192.168.56.110`. Use `make p1` / `make p2` to automatically halt the other environment before starting.

### `kubectl` version skew with K3d
If `kubectl version --client` is more than ±1 minor version away from `k3d`'s K3s version, consider pinning `kubectl` to match `k3d`'s K3s minor version.
