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

Plan 9-style remote compute, `/nix/store` injection, and `/net` borrowing — four compact, zero-dependency binaries written in [Tektite](https://github.com/jpetrucciani/tektite) (`.tek`): 100% static musl ELFs on Linux (**958 KiB–2.5 MiB** each, **6.6 MiB** total Nix closure) and native Mach-O binaries on `aarch64-darwin`.

| Tool             | One-liner                                               | What you borrow                                                        | Auth / Transport                                                                                   |
| ---------------- | ------------------------------------------------------- | ---------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| **`fore`**       | **Remote compute, local filesystem**                    | Remote CPU/RAM/GPU while editing & compiling your local `$PWD`         | Plain `ssh -T` (`~/.ssh/config`, `ssh-agent`, ProxyJump) + binary `back9-mux` + `9P2000.L`         |
| **`wedge`**      | **Hot-inject `/nix/store` into pods or bare SSH hosts** | Local Nix tools (`strace`, `rg`, `tcpdump`, `gdb`) anywhere            | `$KUBECONFIG` + K8s EphemeralContainers/WS `/exec` or `ssh -T` + read-only `9P2000.L` closure      |
| **`hook`**       | **Borrow remote `/net` for one command**                | Remote pod/host DNS + VPC/ClusterIP routing for a single local command | Local `CLONE_NEWUSER\|CLONE_NEWNET` + `tun0` ↔ `back9-mux` NetL3 ↔ remote zero-priv TCP/UDP egress |
| **`back9-stub`** | **Tiny static remote sidecar (~982 KiB)**               | Runs on the remote host/pod (`--mode fore\|wedge\|hook`, `--stdio`)    | Speaks binary `back9-mux` over `stdin`/`stdout` (zero open ports, zero daemon)                     |

## How It Works

Plan 9 treated filesystems, compute, and `/net` as interchangeable namespaces served over a simple binary protocol (`9P`). `back9` brings that model to Linux, SSH, Nix, and Kubernetes using one tiny remote sidecar ([`back9-stub`](docs/back9-stub.md)) and a single flow-controlled multiplexer (`back9-mux`) over `stdin`/`stdout` — no background daemons, no open ports, and no two-way file sync:

- **[`fore`](docs/fore.md):** Serves your local `$PWD` over confined `9P2000.L` (`sys_resolve_beneath`) and multiplexes `NineP` + `Stdio` + prioritized Stream 0 signals/resize over `ssh -T` to `back9-stub`, so remote builds read and write your local files directly.
- **[`wedge`](docs/wedge.md):** Computes the transitive Nix closure for a tool (`strace`, `tcpdump`, `gdb`), exposes _only_ those paths over read-only `9P2000.L`, attaches `back9-stub` via Kubernetes `EphemeralContainers` + WebSocket `/exec`, and degrades gracefully from kernel `v9fs` (Tier 1) → `/dev/fuse` (Tier 2) → zero-privilege closure materialization (Tier 3) inside `FROM scratch` pods.
- **[`hook`](docs/hook.md):** Isolates a single local command inside a user+net namespace (`CLONE_NEWUSER|CLONE_NEWNET`) with `tun0` and a private `resolv.conf`, tunnels verified IPv4 packets over `back9-mux` (`NetL3`), and forwards TCP/UDP egress in userspace on the remote side with zero `CAP_NET_ADMIN`.

> **Status (`v0.2.0`):** All three tools (**`fore`**, **`wedge`**, and **`hook`**) plus **`back9-stub`** are live end-to-end in pure `.tek` — including streaming binary `back9-mux`, confined writable & closure-filtered `9P2000.L`, rootless Linux `/dev/fuse` 7.x mounts + Tier-3 zero-privilege 9P closure materialization, interactive PTY/signal forwarding, SHA-256-verified single-connection SSH auto-bootstrap, direct mTLS Kubernetes EphemeralContainers + RFC 6455 WebSocket `/exec`, and isolated `CLONE_NEWUSER|CLONE_NEWNET` `tun0` L3 TCP/UDP/DNS tunneling.

---

## Install & Build

### Prebuilt Releases

Release archives (`back9-vX.Y.Z-<system>.tar.gz`, bundling all four binaries, shell completions, and manpages), standalone binaries, and `SHA256SUMS.txt` are available for `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin` on [GitHub Releases](https://github.com/jpetrucciani/back9/releases) and `https://static.g7c.us/back9/<version>/bin/<system>/<bin>`. See [Getting Started](docs/getting-started.md) for checksum-verified download commands.

### Build with Nix (`pkgs.buildTektite`)

Build and verify all four binaries inside a Nix sandbox (100% static musl ELFs on Linux; native Mach-O on `aarch64-darwin`):

```bash
nix-build -A pkg
export PATH="$PWD/result/bin:$PATH"
```

### Build Directly with Tektite

Inside the pinned dev shell (`direnv allow` or `nix-shell`; omit `--static` on `aarch64-darwin`):

```bash
tektite build --release --static --bin back9-stub . -o target/release/back9-stub
tektite build --release --static --bin fore       . -o target/release/fore
tektite build --release --static --bin wedge      . -o target/release/wedge
tektite build --release --static --bin hook       . -o target/release/hook
export PATH="$PWD/target/release:$PATH"
```

All four binaries also expose `-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, and `--mcp-serve`.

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

- [`fore`](docs/fore.md) — confined `9P2000.L` + TCP/stdio mux + SSH execution
- [`wedge`](docs/wedge.md) — Nix closure filtering + Tier-3 `--materialize`
- [`hook`](docs/hook.md) — `NetL3` IPv4/TCP/UDP egress + isolated `resolv.conf`
- [`back9-stub`](docs/back9-stub.md) — `--stdio` server + Tier 1/2/3 mount negotiation

---

## Workspace Layout

```text
back9/
├── tektite.toml                    # Package manifest (`capabilities = ["sys_raw"]`) & 4 `[[bin]]` targets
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
│   └── back9-net/                  # L3 IPv4/TCP/UDP framing, WebSocket codec, K8s ephemeral patch builder
├── bins/
│   ├── fore.tek                    # Remote compute, local filesystem
│   ├── wedge.tek                   # Hot-inject /nix/store into scratch/distroless pods
│   ├── hook.tek                    # Borrow remote /net for one command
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
