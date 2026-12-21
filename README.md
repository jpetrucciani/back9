<p align="center">
  <img src="docs/public/back9.svg" alt="back9" width="160" />
</p>

<h1 align="center">back9</h1>

<p align="center">
  <a href="https://back9.gemologic.dev">Docs</a> ·
  <a href="docs/use-cases.md">Use Cases</a> ·
  <a href="#install--build">Install</a> ·
  <a href="#quick-local-smoke-test">Smoke Test</a> ·
  <a href="docs/architecture.md">Architecture</a> ·
  <a href="docs/VERIFICATION.md">Verification</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

Plan 9-style remote compute, `/nix/store` injection, remote filesystem mounts, bidirectional `/net` borrowing, and Kubernetes-native workflows — eight compact, zero-dependency binaries written in [Tektite](https://github.com/jpetrucciani/tektite) (`.tek`): 100% static musl ELFs on Linux (**1.1–2.5 MiB** each) and native Mach-O binaries on `aarch64-darwin`.

| Tool             | One-liner                                              | What you borrow / do                                                                            | Auth / Transport                                                                                   |
| ---------------- | ------------------------------------------------------ | ----------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| **`fore`**       | **Remote compute, local filesystem**                   | Remote CPU/RAM/GPU or Pod/container runtime while editing & compiling your local `$PWD`         | `ssh://`, `k8s://`, `docker://`, `podman://` + binary `back9-mux` + `9P2000.L` (FUSE or Tier 3)    |
| **`wedge`**      | **Hot-inject `/nix/store` & `tekbox` anywhere**        | Local Nix tools (`strace`, `rg`, `tcpdump`, `gdb`) + `tekbox` in pods, containers, or SSH hosts | `k8s://` (mTLS/WS `/exec`), `docker://` / `podman://`, or `ssh -T` + read-only `9P2000.L` closure  |
| **`hook`**       | **Borrow remote `/net` for one command**               | Remote pod/host DNS + VPC/ClusterIP outbound routing for a single local command                 | Local `CLONE_NEWUSER\|CLONE_NEWNET` + `tun0` ↔ `back9-mux` NetL3 ↔ remote zero-priv TCP/UDP egress |
| **`chip`**       | **Mount remote pod/container/SSH dir locally**         | Remote Pod, PVC, Docker/Podman, or SSH filesystem directly in local `$PWD` (or `--pull`)        | Local rootless `/dev/fuse` (or `--pull`) ↔ `back9-mux` ↔ remote `9P2000.L` (`--ro` optional)       |
| **`slice`**      | **Intercept or mirror inbound traffic to `localhost`** | Live Pod, container, or SSH inbound TCP/HTTP (`--header` personal intercept or `--mirror`)      | `k8s://`, `docker://`, `podman://`, or `ssh -T` ↔ `back9-mux` TCP stream mux ↔ `127.0.0.1:<port>`  |
| **`fairway`**    | **Literal Plan 9 `/k8s` FUSE filesystem**              | Mount pods, logs, services, ConfigMaps & decoded Secrets as local files (`ls`, `cat`, `rg`)     | Built-in HTTPS/mTLS K8s client (`$KUBECONFIG` / `--api-url`) + rootless `/dev/fuse` / `--snapshot` |
| **`scramble`**   | **Selector-wide multi-pod & container fan-out**        | Zero-`kubectl` `ps`, color-tagged `logs -f`, and `exec` across `k8s://<ns>/<sel>` or Docker     | Built-in HTTPS/mTLS K8s REST + RFC 6455 WebSocket `/exec` or `docker`/`podman`                     |
| **`back9-stub`** | **Tiny static remote sidecar (~1.1 MiB)**              | Runs on the remote host/container/pod (`--mode fore\|wedge\|hook\|chip\|slice`, `--stdio`)      | Speaks binary `back9-mux` over `stdin`/`stdout` (zero open ports, zero daemon)                     |

## How It Works

Plan 9 treated filesystems, compute, and `/net` as interchangeable namespaces served over a simple binary protocol (`9P`). `back9` brings that model to Linux, SSH, Nix, Docker/Podman, and Kubernetes using one tiny remote sidecar ([`back9-stub`](docs/back9-stub.md)) and a single flow-controlled multiplexer (`back9-mux`) over `stdin`/`stdout` — no background daemons, no cluster operators, no open ports, and no two-way file sync:

- **[`fore`](docs/fore.md):** Serves your local `$PWD` over confined `9P2000.L` (`sys_resolve_beneath`) and multiplexes `NineP` + `Stdio` + prioritized Stream 0 signals/resize over `ssh -T`, `k8s://` (mTLS WebSocket `/exec`), or `docker://`/`podman://` to `back9-stub` (Tier-2 FUSE with automatic Tier-3 fallback inside FUSE-less containers/pods).
- **[`wedge`](docs/wedge.md):** Computes the transitive Nix closure for any requested tool (`-p`/`--pkg`, `-N`/`--nix`, or auto-inferred from `$PATH`), exposes _only_ those paths plus [`tekbox`](https://tekbox.gemologic.dev) (130 built-in Unix applets & POSIX `sh`) over read-only `9P2000.L`, attaches `back9-stub` via Kubernetes `EphemeralContainers` + WebSocket `/exec` (`k8s://`), Docker/Podman (`docker://`, `podman://`), or `ssh -T`, and degrades gracefully from kernel `v9fs` (Tier 1) → `/dev/fuse` (Tier 2) → zero-privilege closure materialization (Tier 3) inside `FROM scratch` containers.
- **[`hook`](docs/hook.md):** Isolates a single local command inside a user+net namespace (`CLONE_NEWUSER|CLONE_NEWNET`) with `tun0` and a private `resolv.conf`, tunnels verified IPv4 packets over `back9-mux` (`NetL3`), and forwards TCP/UDP egress in userspace on the remote side with zero `CAP_NET_ADMIN`.
- **[`chip`](docs/chip.md):** The mirror of `fore` — runs a confined `9P2000.L` server inside `back9-stub --mode chip` (auto-resolving `/proc/1/root` for `FROM scratch` pods) and mounts it into a private rootless `/dev/fuse` view locally (or pulls it with `--pull` on macOS/FUSE-less hosts, zero `tar`).
- **[`slice`](docs/slice.md):** The mirror of `hook` — listens on a remote Pod/Container/SSH port and multiplexes inbound TCP/HTTP streams over `back9-mux` directly to `localhost:<port>`, with optional HTTP `--header` personal intercepts and `--mirror` shadow traffic backed by `--fallback`. Paired with `hook`, it replaces Telepresence with zero cluster-side daemon.
- **[`fairway`](docs/fairway.md):** Mounts a Kubernetes cluster or namespace as a local Plan 9-style rootless FUSE tree (`namespaces/<ns>/{pods,services,configmaps,secrets}/...`, with automatic base64 decoding for Secrets) or exports it via `--snapshot`.
- **[`scramble`](docs/scramble.md):** Fans out `ps`, color-tagged `logs -f` (replacing `stern`), and `exec` across every Kubernetes pod matching a label selector (`k8s://<ns>/<selector>`) or matching Docker/Podman containers — with zero `kubectl`.

> **Status (`v0.2.3`):** All seven tools (**`fore`**, **`wedge`**, **`hook`**, **`chip`**, **`slice`**, **`fairway`**, **`scramble`**) plus **`back9-stub`** are live end-to-end in pure `.tek` across Kubernetes (`k8s://`), Docker (`docker://`), Podman (`podman://`), SSH (`ssh://`), and local `--stub` verification.

---

## Install & Build

### Prebuilt Releases

Release archives (`back9-vX.Y.Z-<system>.tar.gz`, bundling all eight binaries, shell completions, and manpages), standalone binaries, and `SHA256SUMS.txt` are available for `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin` on [GitHub Releases](https://github.com/jpetrucciani/back9/releases) and `https://static.g7c.us/back9/<version>/bin/<system>/<bin>`. See [Getting Started](docs/getting-started.md) for checksum-verified download commands and manual `tektite build` instructions.

### Build with Nix (`pkgs.buildTektite`)

Build and verify all eight binaries inside a Nix sandbox (100% static musl ELFs on Linux; native Mach-O on `aarch64-darwin`):

```bash
nix-build -A pkg
export PATH="$PWD/result/bin:$PATH"
```

All eight binaries also expose `-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, and `--mcp-serve`.

---

## Quick Local Smoke Test

No remote host or Kubernetes cluster is required to verify the built binaries and wire protocols locally:

```bash
tektite test .
tektite test --doc .
./scripts/verify-tla.sh

back9-stub --mode fore
fore --stub "$(command -v back9-stub)" --mount "$PWD"
fore --stub "$(command -v back9-stub)" --mount "$PWD" -- ls -la
```

For full per-tool usage, options, mount tiers, and local examples, see:

- [`fore`](docs/fore.md) — confined `9P2000.L` + `back9-mux` across SSH, K8s pods, and Docker/Podman
- [`wedge`](docs/wedge.md) — `/nix/store` & `tekbox` injection (`k8s://`, `docker://`, `podman://`, SSH)
- [`hook`](docs/hook.md) — `NetL3` IPv4/TCP/UDP egress + isolated `resolv.conf`
- [`chip`](docs/chip.md) — local rootless FUSE mount / `--pull` of remote pods, containers, or SSH dirs
- [`slice`](docs/slice.md) — inbound TCP/HTTP intercept (`--header`) & `--mirror` to `localhost`
- [`fairway`](docs/fairway.md) — literal Plan 9 `/k8s` rootless FUSE tree (`--snapshot` for macOS)
- [`scramble`](docs/scramble.md) — selector-wide multi-pod & container `ps`, `logs -f`, and `exec`
- [`back9-stub`](docs/back9-stub.md) — `--stdio` sidecar (`fore|wedge|hook|chip|slice`) + Tier 1/2/3 mounts

---

## Workspace Layout

```text
back9/
├── tektite.toml                    # Package manifest (`capabilities = ["sys_raw"]`) & 8 `[[bin]]` targets
├── default.nix                     # Pinned Nix dev environment (`nixup --with_tektite`) & `buildTektite` pkg
├── CHANGELOG.md                    # Keep a Changelog 1.1.0 release notes
├── LICENSE                         # MIT
├── .github/workflows/
│   ├── ci.yml                      # Fast tektite checks + Nix buildTektite + TLA+ + changelog sync
│   ├── release.yml                 # tektite.toml version-bump GitHub Release + R2 static mirror
│   └── docs.yml                    # VitePress GitHub Pages deploy (back9.gemologic.dev)
├── crates/
│   ├── back9-mux/                  # Stream 0 control + credit-based binary wire multiplexer
│   ├── back9-9p/                   # Pure-.tek writable 9P2000.L LocalFS (confinement) & NixStore providers
│   ├── back9-fuse/                 # Pure-.tek Linux FUSE 7.x userspace filesystem bridge over 9P2000.L
│   └── back9-net/                  # K8s HTTPS/mTLS + JSON parsers, WebSocket codec, L3 egress & HTTP header matcher
├── bins/
│   ├── fore.tek                    # Remote compute, local filesystem
│   ├── wedge.tek                   # Hot-inject /nix/store & tekbox into K8s pods, Docker/Podman, or SSH hosts
│   ├── hook.tek                    # Borrow remote /net for one command
│   ├── chip.tek                    # Mount remote Pod/container/SSH dir locally (or --pull) over 9P2000.L
│   ├── slice.tek                   # Intercept or mirror remote inbound TCP/HTTP traffic to localhost
│   ├── fairway.tek                 # Literal Plan 9 /k8s rootless FUSE filesystem tree (or --snapshot)
│   ├── scramble.tek                # Selector-wide multi-pod & container fan-out (`ps`, `logs`, `exec`)
│   └── back9_stub.tek              # Static remote sidecar (`--mode`, `--stdio`)
├── docs/                           # VitePress documentation site + VERIFICATION.md
├── scripts/
│   └── verify-tla.sh               # Local & CI everystate TLA+ verification runner
├── tests/
│   └── back9_e2e_test.tek          # End-to-end Tektite tests
└── tla/
    ├── Back9MuxFlowControl.tla     # Formal flow-control model (`everystate`)
    ├── Back9MuxFlowControl.cfg
    ├── Back9MuxFlowControlBrokenOverflow.cfg
    └── Back9MuxFlowControlBrokenControlStarvation.cfg
```

---

## Formal Verification

`back9-mux` flow-control invariants (`CreditBounds`, `BoundedInflight`, `ClosedMeansEmpty`, `ControlNeverStarved`) and two mutation-kill configs are exhaustively model-checked with `everystate`. See [`docs/VERIFICATION.md`](docs/VERIFICATION.md) for the full ledger and rerun commands.

---

## License

[MIT](LICENSE)
