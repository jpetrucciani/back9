# Use Cases & Workflows

`back9` replaces heavy daemons, file syncers, VPN clients, and debug-image rebuilds with single-command, zero-footprint workflows. This guide covers **when to reach for each tool**, **exact commands**, and **how to test everything locally** before touching a remote server or cluster.

## Which Tool Should I Reach For?

| What you want to do                                                          | Tool                        | What stays local                     | What runs remote                                         | Replaces                                          |
| ---------------------------------------------------------------------------- | --------------------------- | ------------------------------------ | -------------------------------------------------------- | ------------------------------------------------- |
| Run a GPU job, build, or Linux test suite against your local `$PWD`          | **[`fore`](/fore)**         | Editor, git repo, SSH keys, `$PWD`   | CPU/RAM/GPU command inside rootless FUSE view            | `rsync`, Mutagen, VS Code Remote, remote git WIP  |
| Bring local Nix tools + `tekbox` (`strace`, `rg`, `tcpdump`, `gdb`) anywhere | **[`wedge`](/wedge)**       | Your `/nix/store` (closure-filtered) | Command in K8s pod, Docker/Podman container, or SSH host | Debug container rebuilds, installing Nix on prod  |
| Let one local command (`psql`, `curl`, `pytest`) use a remote network        | **[`hook`](/hook)**         | The command, your scripts & configs  | Unprivileged TCP/UDP/DNS egress on pod/host              | `kubectl port-forward` chains, VPNs, Telepresence |
| Mount a remote pod, PVC, container, or SSH dir locally (or `--pull`)         | **[`chip`](/chip)**         | Your `rg`, `sqlite3`, `$EDITOR`      | Confined `9P2000.L` server (`--ro` optional, zero `tar`) | `kubectl cp`, ad-hoc PVC debug pods, `sshfs`      |
| Route or mirror inbound pod/container/SSH traffic to `localhost:<port>`      | **[`slice`](/slice)**       | Your local dev server on `:3000`     | Zero-priv TCP/HTTP proxy (`--header` + `--mirror`)       | Telepresence intercepts, mirrord, Envoy sidecars  |
| Browse K8s pods, logs, ConfigMaps & decoded Secrets as local files           | **[`fairway`](/fairway)**   | Your `ls`, `cat`, `rg`, `jq`         | Built-in HTTPS/mTLS K8s API reads (zero `kubectl`)       | `kubectl get/describe/logs` boilerplate           |
| Tail logs, inspect `ps`, or `exec` across a label selector or Docker group   | **[`scramble`](/scramble)** | Color-tagged `[pod]` terminal output | Parallel K8s REST/WebSocket or Docker/Podman fan-out     | `stern`, `kubectl-foreach`, shell `for` loops     |

---

## `fore` — Remote Compute, Local Filesystem

Reach for `fore` whenever your source tree lives on your laptop/workstation, but the **CPU, RAM, GPU, Linux kernel, or container/pod runtime** you need is on a remote SSH host, Kubernetes pod (`k8s://`), or Docker/Podman container (`docker://`, `podman://`).

### Train or Benchmark on a Remote GPU Box

Keep your editor, git history, and credentials local while the GPU box reads your code and writes checkpoints straight back to your local directory:

```bash
fore jacobi@gpu-box -- uv run python train.py --epochs 20
fore jacobi@gpu-box -- nvidia-smi
```

### Offload Heavy Rust, C++, or Nix Builds

Skip `rsync` loops, Mutagen daemons, and throwaway WIP commits:

```bash
fore jacobi@epyc-builder -- cargo test --release
fore jacobi@epyc-builder -- nix-build -A pkg
```

### Run Linux-Only Tests From macOS

Edit Linux FUSE/namespace/syscall code on an Apple Silicon Mac and execute tests natively on a Linux host against your local checkout:

```bash
fore jacobi@linux-dev -- cargo nextest run
fore -t jacobi@linux-dev -- bash   # interactive PTY shell (-t, like ssh -t)
```

### Disposable Cloud / Spot VMs & Air-Gapped Hosts

- **Shared / spot instances:** `fore` exposes _only_ `--mount` (default `$PWD`) with `sys_resolve_beneath_path` confinement — it never copies your `~/.ssh`, `~/.aws`, or sibling directories onto the box, and the private FUSE mount disappears automatically when the command exits.
- **Air-gapped / firewalled hosts (or unreleased local builds):** Stream a local Linux `back9-stub` directly over `ssh` stdin instead of downloading from `static.g7c.us`:

```bash
fore jacobi@hpc-node --push-stub ./back9-stub --mount "$PWD" -- ./run-sim
```

### How `fore` Runs Under the Hood

1. Opens a **single** `ssh -T` connection using your existing `~/.ssh/config`, `ssh-agent`, and `ProxyJump`.
2. Checks `PATH` for a matching `back9-stub`; otherwise downloads and verifies its SHA-256 into `~/.cache/back9/back9-stub-<ver>`, then `exec`s `back9-stub --mode fore --stdio`.
3. `back9-stub` enters an unprivileged `CLONE_NEWUSER|CLONE_NEWNS` namespace and mounts your local `--mount` directory over `/dev/fuse` (no `fusermount3`, no root) backed by `fore`'s writable `9P2000.L` server.
4. By default, `stdout` and `stderr` stay cleanly separated (safe for pipes, CI, and `timeout`). Pass `-t` / `--tty` for raw-mode interactive TUIs/shells with `SIGWINCH` resize and `SIGINT`/`SIGTERM` forwarding.

---

## `wedge` — Bring `/nix/store` & `tekbox` Anywhere

Reach for `wedge` whenever a running **Kubernetes pod** (including literal `FROM scratch` or distroless containers), **Docker or Podman container**, or **bare Linux SSH host** lacks the debugging or CLI tools you already have in your local `/nix/store`.

### Debug a Live `FROM scratch` or Distroless Pod Without Restarting It

Rebuilding an image with debug tools destroys the live failure state. `wedge` attaches a tiny (~1 MiB) `FROM scratch` `back9-stub` ephemeral container to the target pod (auto-detecting the container name!), injects [`tekbox`](https://tekbox.gemologic.dev) (130 built-in Unix applets + POSIX `sh`) by default, and exposes _only_ the requested Nix closure over read-only `9P2000.L`:

```bash
# Zero flags — drop straight into interactive `tekbox sh` (130 applets) inside a FROM scratch pod:
wedge k8s://prod/api-7f8b9c

# One-shot command — auto-infers `strace` from your local $PATH -> /nix/store closure:
wedge k8s://prod/api-7f8b9c -- strace -p 1 -f

# Inject multiple tools via -p/--pkg or a custom Nix expression (`{ pkgs }: [...]`, `pkgs: [...]`, buildEnv, or .nix file):
wedge k8s://prod/payments-0 -p strace,tcpdump,jq
wedge k8s://prod/worker-2 --nix '{ pkgs }: [ pkgs.sqlite pkgs.jq pkgs.ripgrep ]'
```

::: tip OIDC / Exec-Plugin Kubeconfigs (`aws eks`, `gcloud`, etc.)
By default, `wedge` connects straight to your Kubernetes API server over built-in TLS 1.3 / mTLS (`$KUBECONFIG` or `~/.kube/config`) with zero `kubectl` dependency. If your kubeconfig uses a dynamic `exec` credential helper (e.g. EKS or GKE), pass `--kubectl` to tunnel over `kubectl exec -i` instead. Pass `--no-tekbox` if you want to skip `tekbox` injection.
:::

### Debug Any Running Docker or Podman Container

Inspect a local or CI Docker/Podman container — even minimal Alpine, distroless, `--read-only`, or `FROM scratch` images — with `tekbox` and your local Nix tools:

```bash
# Interactive `tekbox sh` + extra Nix tools inside the container's own mount/PID/net namespaces:
wedge docker://my-api -p jq,ripgrep,sqlite

# One-shot command (auto-infers `jq` from your host $PATH, cleans up /nix/store on exit):
wedge podman://my-worker -- jq . /app/state.json

# Hardened `--read-only` or `FROM scratch` container (auto-falls back to sidecar sharing PID + net):
wedge docker://scratch-service --sidecar --nix '{ pkgs }: [ pkgs.strace pkgs.tcpdump ]'
```

### Bring Your Nix Tools & `tekbox` to Any Bare Linux SSH Host

SSH onto a stripped Ubuntu, Debian, Alpine, or RHEL server without installing Nix or mutating the host:

```bash
# Drop into `tekbox sh` + your custom Nix tools on a bare server:
wedge jacobi@bare-ubuntu --nix '{ pkgs }: [ pkgs.ripgrep pkgs.jq pkgs.htop ]'

# One-shot ripgrep or jq (auto-inferred from your local $PATH):
wedge jacobi@bare-ubuntu -- rg "ERROR" /var/log/
wedge bare-ubuntu --nix ./debug-tools.nix
```

### How `wedge` Handles Dynamically Linked Nix Binaries & Locked-Down Pods

- **Closure isolation:** `wedge` resolves the transitive closure (`nix-store -qR`) and configures its read-only `9P2000.L` server to serve _only_ those top-level store entries. Sibling paths in your local `/nix/store` return `ENOENT`, and writes return `EROFS`.
- **Native `/nix/store` inside pods:** The published `FROM scratch` `ghcr.io/jpetrucciani/back9-stub:v<version>` image pre-creates empty `/tmp` and `/nix/store` directories, so `back9-stub` mounts (Tier 2 `/dev/fuse`) or materializes (Tier 3 zero-priv 9P) directly at `/nix/store` with **zero `/bin/sh` and zero `/bin/rm`**.
- **Unprivileged non-Nix SSH hosts & non-root containers:** When `/` is read-only and `/nix/store` doesn't exist, `back9-stub` mounts in `/tmp/back9-wedge-<pid>` and generates per-binary `ld-linux --library-path` wrappers under `/tmp/back9-wbin-<pid>` — leaving host `LD_LIBRARY_PATH` untouched so host binaries never clash with Nix's glibc.

---

## `hook` — Borrow Remote `/net` for One Command

Reach for `hook` whenever a **local command** needs to resolve internal CoreDNS / VPC hostnames or reach private ClusterIP / RDS / bastion-only endpoints — without configuring a system-wide VPN or juggling `kubectl port-forward` tunnels.

### Query Private Databases & Caches With Local Clients

```bash
# Connect local psql to an internal Kubernetes Service:
hook k8s://prod/api-0 -- psql postgres://app@postgres.prod.svc.cluster.local/main

# Ping an internal Redis instance:
hook k8s://prod/api-0 -- redis-cli -h cache.prod.svc.cluster.local ping
```

### Run Local Integration Tests Against Staging or VPC Services

Keep your test runner, debugger, and local edits on your workstation while every DNS query, UDP packet, and TCP socket from that process exits from the target pod or bastion:

```bash
hook k8s://staging/gateway-0 -- pytest tests/integration/
hook jacobi@vpc-bastion -- cargo test --test staging_e2e
```

### Call Internal HTTP / gRPC / Prometheus Endpoints

```bash
hook k8s://monitoring/prometheus-0 -- curl -fsS http://prometheus.monitoring.svc.cluster.local:9090/api/v1/targets
hook jacobi@corp-jump -- grpcurl -plaintext internal-auth.corp:9090 list
```

### Verify Egress IP, Firewall Rules, or Split-Horizon DNS

```bash
# Check outbound IP / DNS resolution as seen from a remote bastion:
hook jacobi@eu-bastion -- curl -fsS https://ifconfig.me
```

### How `hook` Runs Under the Hood

1. Connects to `back9-stub --mode hook --stdio` over SSH (with single-connection SHA-256 auto-bootstrap) or `k8s://<ns>/<pod>` WebSocket `/exec` while still in your host network namespace.
2. Enters an unprivileged `CLONE_NEWUSER|CLONE_NEWNET|CLONE_NEWNS` sandbox locally, creates `tun0` (`10.200.0.2/24`, default route via `10.200.0.1`), and bind-mounts a private `/etc/resolv.conf` (`nameserver 10.200.0.1`) — leaving your host's network and `/etc/resolv.conf` untouched.
3. Tunnels raw IPv4 packets over `back9-mux` Stream 3 (`NetL3`) to `back9-stub`, which performs zero-`CAP_NET_ADMIN` userspace UDP/DNS/TCP egress on the remote side and streams reply packets back into `tun0`.
4. When your command exits, the network namespace, `tun0`, and tunnel disappear automatically.

---

## `chip` — Mount Remote Pods, Containers & SSH Dirs Locally

Reach for `chip` whenever you want to inspect, search, query, or pull files from a running **Kubernetes pod** (including `FROM scratch` pods where `kubectl cp` fails due to missing `tar`), **Docker/Podman container**, or **SSH host** using your local tools:

```bash
# Search a FROM scratch pod's logs read-only with local ripgrep:
chip --ro k8s://prod/api-0:/var/log -- rg "timeout" .

# Query a live SQLite DB inside a pod or Docker container:
chip --ro k8s://prod/worker-0:/data -- sqlite3 jobs.db "SELECT count(*) FROM jobs;"
chip docker://my-api:/app -- rg "TODO" .

# Pull a directory tree without FUSE or tar (works on macOS too):
chip k8s://prod/api-0:/var/log/app --pull ./prod-logs
```

---

## `slice` — Intercept or Mirror Inbound Traffic to `localhost`

Reach for `slice` whenever you want inbound requests hitting a remote **Kubernetes pod**, **Docker/Podman container**, or **SSH host** routed straight to your local dev server on `localhost:<port>` — with zero cluster-side traffic-manager daemon:

```bash
# Full TCP intercept (HTTP, gRPC, raw TCP):
slice k8s://staging/api-0 9080:3000
slice docker://my-gateway 9080:3000

# Personal HTTP header intercept (only X-Dev: jacobi hits your laptop; everything else goes to --fallback):
slice k8s://staging/api-0 9080:3000 --header "X-Dev: jacobi" --fallback 127.0.0.1:8080

# Live traffic mirroring (caller gets --fallback response; laptop receives a live shadow copy):
slice k8s://prod/api-0 9080:3000 --mirror --fallback 127.0.0.1:8080
```

---

## `fairway` — Browse Kubernetes as a Plan 9 `/k8s` Tree

Reach for `fairway` whenever you want to grep across every pod's logs in a namespace, diff ConfigMaps, or inspect base64-decoded Secrets using ordinary Unix tools:

```bash
# Search every pod's logs in prod with local ripgrep:
fairway -n prod -- sh -c 'rg "ERROR|timeout" namespaces/prod/pods/*/logs'

# Inspect a ConfigMap or decoded Secret directly with cat:
fairway -n prod -- cat namespaces/prod/configmaps/api-cfg/config.yaml
fairway -n prod -- cat namespaces/prod/secrets/db-creds/password

# Export a zero-FUSE snapshot on macOS:
fairway -n prod --no-secrets --snapshot ./prod-dump
```

---

## `scramble` — Selector-Wide Multi-Pod & Container Fan-Out

Reach for `scramble` whenever you want `ps`, color-tagged `logs -f`, or `exec` across every replica matching a Kubernetes label selector or Docker/Podman filter — with zero `kubectl` and zero `stern`:

```bash
scramble ps k8s://prod/app=api
scramble logs k8s://prod/app=api --tail 100 -f
scramble exec k8s://prod/app=api -- cat /proc/loadavg
scramble exec docker://worker -- hostname
```

---

## Composing Tools Together

### Replace Telepresence With Zero Cluster-Side Daemon (`hook` + `slice`)

Run your service locally with full outbound access to cluster CoreDNS, ClusterIPs, and private DBs (`hook`) while routing only your `X-Dev` inbound staging requests straight to `localhost:3000` (`slice`):

```bash
# Terminal 1 — outbound cluster network for your local dev server:
hook k8s://staging/api-0 -- cargo run

# Terminal 2 — inbound header-filtered intercept to localhost:3000:
slice k8s://staging/api-0 9080:3000 --header "X-Dev: jacobi" --fallback 127.0.0.1:8080
```

### Live Production Incident Triage (`hook` + `wedge` + `chip`)

In terminal 1, reproduce an internal gRPC/HTTP failure directly from your laptop against the cluster network:

```bash
hook k8s://prod/api-0 -- curl -v http://payments.prod.svc.cluster.local:8080/charge
```

In terminal 2, watch live syscalls inside the `FROM scratch` payments pod without restarting it:

```bash
wedge k8s://prod/payments-0 -- strace -p 1 -e trace=network
```

In terminal 3, search the pod's log directory read-only with local ripgrep (zero `tar`):

```bash
chip --ro k8s://prod/payments-0:/var/log -- rg "timeout" .
```

### Zero-Trust Remote Builds (`fore`)

Run builds or ML experiments on an internal VPC/GPU host that holds access to private datasets or artifact registries, while your local repo never leaves your workstation and never copies SSH/git secrets onto the builder:

```bash
fore jacobi@vpc-gpu-01 --mount "$PWD" -- python3 eval.py
```

---

## Try Locally (Zero Remote Host Needed)

You can exercise the exact production wire protocols, kernel FUSE mounts, closure filtering, `tun0` tunneling, remote filesystem mounts, and inbound traffic intercepts on a single Linux machine using `--stub`:

```bash
# Build all eight static binaries with Nix:
nix-build -A pkg
export PATH="$PWD/result/bin:$PATH"

# 1. fore — live rootless FUSE mount + writable 9P2000.L:
mkdir -p /tmp/fore-demo && echo "hello" > /tmp/fore-demo/in.txt
fore --stub "$(command -v back9-stub)" --mount /tmp/fore-demo -- sh -c 'cat in.txt && echo ok > out.txt'
cat /tmp/fore-demo/out.txt

# 2. wedge — live default tekbox + closure-filtered 9P2000.L (Tier-2 FUSE & Tier-3 zero-priv):
wedge --stub "$(command -v back9-stub)" -- tekbox --version
wedge --stub "$(command -v back9-stub)" --tier3 --no-tekbox -- jq --version

# 3. hook — live CLONE_NEWUSER|CLONE_NEWNET + tun0 + DNS + HTTPS egress:
hook --stub "$(command -v back9-stub)" -- sh -c 'cat /etc/resolv.conf && cat /proc/net/dev'
hook --stub "$(command -v back9-stub)" -- curl -fsS https://ifconfig.me

# 4. chip — mount a remote directory locally via rootless FUSE (or --pull):
chip --ro --stub "$(command -v back9-stub)" --remote-root /tmp/fore-demo -- cat in.txt

# 5. slice — intercept inbound TCP/HTTP to a local port (foreground; Ctrl-C to stop):
# slice --stub "$(command -v back9-stub)" 18080:13000

rm -rf /tmp/fore-demo
```

`fairway` and `scramble` can also be exercised locally against `kubectl proxy` (`--api-url http://127.0.0.1:8001`) or running Docker/Podman containers (`scramble ps docker://`).

---

## Platform & Privilege Matrix

| Tool           | Local Client OS                    | Remote Target OS              | Root / `CAP_SYS_ADMIN` / `CAP_NET_ADMIN` Needed?          | Remote Dependencies                                          |
| -------------- | ---------------------------------- | ----------------------------- | --------------------------------------------------------- | ------------------------------------------------------------ |
| **`fore`**     | Linux, macOS                       | Linux (SSH/K8s/Docker/Podman) | **No** (Tier-2 FUSE or Tier-3 zero-priv 9P)               | `sshd`, K8s `/exec`, or `docker`/`podman`                    |
| **`wedge`**    | Linux, macOS                       | Linux (K8s/Docker/Podman/SSH) | **No** (Tier-2 FUSE or Tier-3 zero-priv 9P)               | K8s `/exec`, `docker`/`podman`, or `sshd`; **no `/bin/sh`**  |
| **`hook`**     | **Linux** (local `tun0`)           | Linux (K8s/SSH)               | **No** (local userns + `/dev/net/tun`; zero remote privs) | `sshd` or K8s `/exec` (zero `CAP_NET_ADMIN` on remote)       |
| **`chip`**     | Linux (FUSE), macOS (`--pull`)     | Linux (K8s/Docker/Podman/SSH) | **No** (local rootless `/dev/fuse` or `--pull`)           | K8s `/exec`, `docker`/`podman`, or `sshd` (**zero `tar`**)   |
| **`slice`**    | Linux, macOS                       | Linux (K8s/Docker/Podman/SSH) | **No** (unprivileged TCP listener & `back9-mux` proxy)    | K8s `/exec`, `docker`/`podman`, or `sshd` (zero privs)       |
| **`fairway`**  | Linux (FUSE), macOS (`--snapshot`) | Kubernetes API                | **No** (local rootless `/dev/fuse` or `--snapshot`)       | Kubernetes API only (zero `kubectl`, zero sidecar)           |
| **`scramble`** | Linux, macOS                       | K8s / Docker / Podman         | **No** (direct HTTPS/mTLS + WebSocket `/exec`)            | Kubernetes API or `docker`/`podman` (zero `kubectl`/`stern`) |
