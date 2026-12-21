# Use Cases & Workflows

`back9` replaces heavy daemons, file syncers, VPN clients, and debug-image rebuilds with single-command, zero-footprint workflows. This guide covers **when to reach for each tool**, **exact commands**, and **how to test everything locally** before touching a remote server or cluster.

## Which Tool Should I Reach For?

| What you want to do                                                    | Tool                  | What stays local                     | What runs remote                              | Replaces                                          |
| ---------------------------------------------------------------------- | --------------------- | ------------------------------------ | --------------------------------------------- | ------------------------------------------------- |
| Run a GPU job, build, or Linux test suite against your local `$PWD`    | **[`fore`](/fore)**   | Editor, git repo, SSH keys, `$PWD`   | CPU/RAM/GPU command inside rootless FUSE view | `rsync`, Mutagen, VS Code Remote, remote git WIP  |
| Bring local Nix tools (`strace`, `rg`, `tcpdump`, `gdb`) to a pod/host | **[`wedge`](/wedge)** | Your `/nix/store` (closure-filtered) | Command inside K8s pod or bare Linux SSH host | Debug container rebuilds, installing Nix on prod  |
| Let one local command (`psql`, `curl`, `pytest`) use a remote network  | **[`hook`](/hook)**   | The command, your scripts & configs  | Unprivileged TCP/UDP/DNS egress on pod/host   | `kubectl port-forward` chains, VPNs, Telepresence |

---

## `fore` — Remote Compute, Local Filesystem

Reach for `fore` whenever your source tree lives on your laptop/workstation, but the **CPU, RAM, GPU, or Linux kernel** you need is on another machine reachable via `ssh`.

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

## `wedge` — Bring `/nix/store` Tools Anywhere

Reach for `wedge` whenever a running **Kubernetes pod** (including literal `FROM scratch` or distroless containers) or a **bare Linux SSH host** lacks the debugging or CLI tools you already have in your local `/nix/store`.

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
- **Unprivileged non-Nix SSH hosts:** When `/` is read-only and `/nix/store` doesn't exist, `back9-stub` mounts at `/tmp/back9-wedge-<pid>`, detects dynamically linked Nix ELFs over 9P, and transparently launches them via the closure's own `ld-linux` + `LD_LIBRARY_PATH` — no root and no `patchelf` needed.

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

## Composing Tools Together

### Live Production Incident Triage (`hook` + `wedge`)

In terminal 1, reproduce an internal gRPC/HTTP failure directly from your laptop against the cluster network:

```bash
hook k8s://prod/api-0 -- curl -v http://payments.prod.svc.cluster.local:8080/charge
```

In terminal 2, watch live syscalls inside the `FROM scratch` payments pod without restarting it:

```bash
wedge k8s://prod/payments-0 -- strace -p 1 -e trace=network
```

### Zero-Trust Remote Builds (`fore`)

Run builds or ML experiments on an internal VPC/GPU host that holds access to private datasets or artifact registries, while your local repo never leaves your workstation and never copies SSH/git secrets onto the builder:

```bash
fore jacobi@vpc-gpu-01 --mount "$PWD" -- python3 eval.py
```

---

## Try All Three Locally (Zero Remote Host Needed)

You can exercise the exact production wire protocols, kernel FUSE mounts, closure filtering, and `tun0` network-namespace tunneling on a single Linux machine using `--stub`:

```bash
# Build all four static binaries with Nix:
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

rm -rf /tmp/fore-demo /tmp/wedge-store
```

---

## Platform & Privilege Matrix

| Tool        | Local Client OS          | Remote Target OS | Root / `CAP_SYS_ADMIN` / `CAP_NET_ADMIN` Needed?          | Remote Dependencies                                               |
| ----------- | ------------------------ | ---------------- | --------------------------------------------------------- | ----------------------------------------------------------------- |
| **`fore`**  | Linux, macOS             | Linux            | **No** (unprivileged userns + `/dev/fuse`)                | `sshd`, `/dev/fuse`, `/bin/sh` (`curl`/`wget` on first run)       |
| **`wedge`** | Linux, macOS             | Linux (K8s/SSH)  | **No** (Tier-2 FUSE or Tier-3 zero-priv 9P)               | K8s `ephemeralcontainers` + `/exec` (or `sshd`); **no `/bin/sh`** |
| **`hook`**  | **Linux** (local `tun0`) | Linux (K8s/SSH)  | **No** (local userns + `/dev/net/tun`; zero remote privs) | `sshd` or K8s `/exec` (zero `CAP_NET_ADMIN` on remote)            |
