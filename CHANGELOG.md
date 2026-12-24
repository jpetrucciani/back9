# Changelog

All notable changes to `back9` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.4] - 2026-12-24

### Added

- **Automatic cleanup for log tracking** (`bins/scramble.tek`) frees the map that tracks per-pod log lengths when `scramble` finishes following logs.

### Changed

- **Upgraded the Nix toolchain to Tektite 0.2.1** (`default.nix`) by updating the pinned `jpetrucciani/nix` revision.

### Fixed

- **Resolved Tektite 0.2.1 lint warnings** (`bins/back9_stub.tek`, `bins/scramble.tek`, `bins/chip.tek`) by simplifying search path and Kubernetes URL construction, using `str_pad_right` for column padding, and removing unused imports.

## [0.2.3] - 2026-12-21

### Fixed

- **EphemeralContainer readiness race (`HTTP 500` on `/exec`) and clean Kubernetes API error reporting** (`crates/back9-net/src/lib.tek`, `bins/{fore,wedge,hook,chip,slice,scramble}.tek`):
  - Removed the premature T=0ms readiness fallback in `k8s_attach_ephemeral_stub` that matched the main container's `running` state before `status.ephemeralContainerStatuses` existed (which caused kubelet `/exec` upgrades to fail with `HTTP 500`), and added fast-fail diagnostics for `ImagePullBackOff`, `ErrImagePull`, `InvalidImageName`, `CreateContainerConfigError`, and `terminated` states.
  - Added retry with backoff (5 attempts, 400ms interval) plus `Origin` header and full HTTP error-body `.message` extraction in `k8s_ws_connect` to absorb transient kubelet CRI startup races and surface exact API server errors if `/exec` still fails.
  - Added `k8s_format_status_error` to extract concise `.message` strings from Kubernetes `Status` JSON, aborted immediately on non-200 pod `GET` before issuing a doomed `PATCH`, and eliminated duplicate secondary error lines across `wedge`, `fore`, `hook`, `chip`, and `slice`.

## [0.2.2] - 2026-12-21

### Fixed

- **Native Kubernetes `user.exec` OIDC/GKE/EKS auth, `context.namespace`, and EphemeralContainer `--hold` lifecycle** (`crates/back9-net/src/lib.tek`, `bins/back9_stub.tek`, `bins/*.tek`):
  - Added native kubeconfig `users[].user.exec` (`command`, `args`, `env`) execution supporting `kubectl oidc-login`, `gke-gcloud-auth-plugin`, `aws eks get-token`, and `kubelogin` without needing `--kubectl`, plus colon-separated `$KUBECONFIG` and `context.namespace` defaults.
  - Added `back9-stub --hold` for `FROM scratch` EphemeralContainer PID 1 liveness, switched readiness polling to inspect `status.ephemeralContainerStatuses` specifically, and surfaced full HTTP/TLS error messages on K8s API failures.

## [0.2.1] - 2026-12-21

### Added

- **`chip` — mount any remote Pod, Docker/Podman container, or SSH directory locally** (`bins/chip.tek`, `bins/back9_stub.tek`, `docs/chip.md`):
  - Exact mirror of `fore`: runs a confined `9P2000.L` server inside `back9-stub --mode chip --stdio` (auto-resolving `/proc/1/root` for `FROM scratch` Kubernetes ephemeral containers and Docker sidecars) and mounts it locally inside an unprivileged `CLONE_NEWUSER|CLONE_NEWNS` + `/dev/fuse` view (zero root, zero `fusermount3`).
  - Supports `--ro` (read-only enforcement at the remote `9P2000.L` server), `--pull <dir>` (zero-FUSE, zero-`tar` 9P snapshot download working on macOS & Linux against `FROM scratch` pods), and `k8s://`, `docker://`, `podman://`, `[ssh://]user@host`, `--kubectl`, `--sidecar`, and `--stub` targets.
- **`slice` — intercept or mirror inbound remote traffic to `localhost`** (`bins/slice.tek`, `bins/back9_stub.tek`, `crates/back9-mux/src/lib.tek`, `crates/back9-net/src/lib.tek`, `docs/slice.md`):
  - Exact mirror of `hook`: listens on a remote Pod, Docker/Podman container, or SSH port and multiplexes concurrent inbound TCP/HTTP connections over `back9-mux` (`kind=4`) straight to `127.0.0.1:<local_port>` with zero `CAP_NET_ADMIN` and zero cluster-side daemon.
  - Supports full TCP intercept, HTTP `--header "Key: Value"` personal intercepts (non-matching traffic seamlessly proxies to `--fallback <host:port>`), and `--mirror` shadow traffic (authoritative response served by `--fallback`, live copy streamed to `localhost`).
- **`fairway` — literal Plan 9 `/k8s` rootless FUSE tree** (`bins/fairway.tek`, `crates/back9-net/src/lib.tek`, `docs/fairway.md`):
  - Mounts Kubernetes namespaces (`pods/<pod>/{status.txt,logs,raw.json}`, `services/<svc>/{summary.txt,raw.json}`, `configmaps/<cm>/<key>`, and base64-decoded `secrets/<sec>/<key>`) locally via unprivileged `CLONE_NEWUSER|CLONE_NEWNS` + `/dev/fuse` with zero `kubectl`, plus `--no-secrets`, `--api-url`, and zero-FUSE `--snapshot <dir>` (works on macOS & Linux).
- **`scramble` — selector-wide multi-pod & container fan-out** (`bins/scramble.tek`, `crates/back9-net/src/lib.tek`, `docs/scramble.md`):
  - Pure-`.tek` zero-`kubectl` / zero-`stern` fan-out across `k8s://<ns>[/<selector>]`, `docker://[filter]`, and `podman://[filter]` supporting `ps`, color-tagged `logs [-f]` (with live new-pod discovery), and direct RFC 6455 WebSocket `exec`.
- **Multi-transport `fore` (`ssh://`, `k8s://`, `docker://`, `podman://`) + automatic Tier-3 fallback** (`bins/fore.tek`, `bins/back9_stub.tek`):
  - Extended `fore` to run local `$PWD` / binaries directly inside Kubernetes pods (`k8s://<ns>/<pod>`, direct mTLS WebSocket or `--kubectl`) and Docker/Podman containers (`docker://<c>`, `podman://<c>`, direct `cp`+`exec` or `--sidecar`) in addition to SSH, with automatic Tier-3 9P materialization when `/dev/fuse` is absent inside standard containers or `FROM scratch` pods.
- **Docker & Podman targets (`docker://` and `podman://`) in `wedge`, `chip`, and `slice`** (`bins/wedge.tek`, `bins/chip.tek`, `bins/slice.tek`, `crates/back9-mux/src/lib.tek`):
  - Auto-detects container daemon architecture, locates or SHA-256-caches a Linux `back9-stub`, and injects directly via `cp`+`exec` inside the container's own namespaces — with automatic fallback to `--sidecar` (`run --rm -i --pid=container:... --network=container:...`) for `--read-only` or `FROM scratch` containers.

### Fixed

- **Zero glibc mismatch on non-root containers & bare SSH hosts in `wedge`** (`bins/back9_stub.tek`):
  - Removed global `LD_LIBRARY_PATH` pollution when mounting outside `/nix/store` (which could break host `/usr/bin/*` binaries on older glibc distros) and replaced it with per-binary `ld-linux --library-path` wrappers under `/tmp/back9-wbin-<pid>`.
- **Clean `/nix/store` teardown & interactive PTY `PATH` in `wedge`** (`bins/back9_stub.tek`):
  - Fixed the `/nix/store/.back9-probe` write check, moved Tier-3 `/nix/store` and FUSE cleanup before `ControlOp::Exit` so zero files are left behind on exit, and propagated `PATH` and `BACK9_NIX_STORE` into interactive PTY `tekbox sh` sessions.
- **Auto-detected `--container` in `hook k8s://`** (`bins/hook.tek`):
  - Defaulted `--container` to empty so `hook k8s://<ns>/<pod>` auto-detects the pod's first container just like `wedge`, `chip`, and `slice`.

## [0.2.0] - 2026-12-20

### Added

- **Pure-Tektite end-to-end `fore` (remote compute, local filesystem)** (`crates/back9-mux/src/lib.tek`, `crates/back9-9p/src/lib.tek`, `crates/back9-fuse/src/lib.tek`, `bins/fore.tek`, `bins/back9_stub.tek`):
  - Streaming binary `back9-mux` wire codec (`u32 len | u32 stream_id | u8 kind | u8 flags`) with `ExecReq`/`ExecAck`, `Resize`, `Signal`, and `Exit` Stream 0 control framing.
  - Full writable pure-`.tek` `9P2000.L` server (`TVERSION`, `TATTACH`, `TWALK`, `TLOPEN`, `TLCREATE`, `TREAD`, `TWRITE`, `TGETATTR`, `TSETATTR`, `TREADDIR`, `TMKDIR`, `TUNLINKAT`, `TRENAMEAT`, `TSYMLINK`, `TREADLINK`, `TLINK`, `TFSYNC`, `TSTATFS`, `TCLUNK`) with `sys_resolve_beneath_path` confinement and symlink-safe `lstat`/escape protection.
  - New `back9-fuse` crate implementing a Linux `/dev/fuse` 7.x userspace filesystem bridge over `back9-mux` Stream 1 with rootless `CLONE_NEWUSER|CLONE_NEWNS` mounting (`sys_fuse_mount`, zero `fusermount3`) and automatic UID/GID remapping.
  - Interactive PTY allocation (`-t`/`--tty`) with raw-mode terminal passthrough, `SIGWINCH` window-resize forwarding, and `SIGINT`/`SIGTERM` forwarding; separate `stdout`/`stderr` pipes by default.
  - Hardened single-connection SSH auto-bootstrap (`mux_ssh_bootstrap_cmd`) checking `PATH` first, verifying `SHA-256` against `back9-stub.sha256` (`curl`/`wget` + `sha256sum`/`shasum`/`openssl` with PID-scoped atomic install), plus `--remote-stub` and `--push-stub` for air-gapped or dev hosts.
- **Pure-Tektite end-to-end `wedge` (`/nix/store` & `tekbox` injection)** (`crates/back9-net/src/lib.tek`, `crates/back9-9p/src/lib.tek`, `crates/back9-fuse/src/lib.tek`, `bins/wedge.tek`, `bins/back9_stub.tek`):
  - Pure-`.tek` `$KUBECONFIG` / `~/.kube/config` parser, HTTPS/mTLS 1.3 Kubernetes API client with automatic container name detection (`k8s://<ns>/<pod>`, `k8s://<pod>`, `PATCH .../ephemeralcontainers` + running-status polling), and RFC 6455 binary WebSocket (`v4.channel.k8s.io`) `/exec` streaming transport, plus `--kubectl` and `--stub` modes.
  - Default-on [`tekbox`](https://tekbox.gemologic.dev) injection (130-applet static toolkit & interactive `tekbox sh` served virtually over `9P2000.L` and auto-cached with SHA-256 verification from `static.g7c.us/tekbox/latest`; disable with `--no-tekbox`), so `wedge k8s://<ns>/<pod>` or `wedge user@host` with no command drops straight into an interactive POSIX shell inside `FROM scratch` pods.
  - Smart tool resolution via `-p`/`--pkg` (bare `$PATH` names auto-`realpath`ed to `/nix/store`, store paths, or `nixpkgs#...` flakes), `-N`/`--nix` (`{ pkgs }: [...]`, `pkgs: [...]`, `buildEnv`, or `.nix` file), and automatic command inference from `<cmd>` after `--`.
  - SSH target support (`[ssh://]user@host` or `~/.ssh/config` host alias) with hardened single-connection SSH auto-bootstrap + `--push-stub` so you can bring local `/nix/store` closures and `tekbox` to any bare Linux SSH server without installing Nix.
  - `back9-stub --mode wedge --stdio` mounts directly at `/nix/store` when `/nix/store` is empty/writable (pre-created in `ghcr.io/jpetrucciani/back9-stub`), or falls back to `/tmp/back9-wedge-<pid>` with automatic closure `ld-linux` + `LD_LIBRARY_PATH` resolution for dynamically linked Nix ELFs on unprivileged non-Nix SSH hosts; resolves commands directly from closure `bin/` directories and cleans up in pure `.tek` (zero `/bin/sh` or `/bin/rm`).
  - Multi-arch (`linux/amd64`, `linux/arm64`) `FROM scratch` OCI image published to `ghcr.io/jpetrucciani/back9-stub:v<version>` in `.github/workflows/release.yml`.
- **Pure-Tektite end-to-end `hook` (single-command remote `/net` borrowing)** (`crates/back9-net/src/lib.tek`, `bins/hook.tek`, `bins/back9_stub.tek`):
  - Unprivileged local `CLONE_NEWUSER|CLONE_NEWNET|CLONE_NEWNS` sandbox configuring `lo` + `tun0` (`10.200.0.2/24`, default route via `10.200.0.1`) and bind-mounting an isolated `/etc/resolv.conf` without modifying the host network.
  - Pure-`.tek` userspace IPv4/UDP/TCP L3 NAT & egress engine (`NetEgressEngine`) on `back9-stub --mode hook --stdio` forwarding UDP, DNS (redirected to remote `/etc/resolv.conf`), and full TCP flows using unprivileged sockets (zero `CAP_NET_ADMIN`) over SSH (with hardened auto-bootstrap), Kubernetes `k8s://<ns>/<pod>`, or local `--stub`.

### Changed

- **Toolchain upgraded to `tektite 0.1.2`** (`default.nix`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`):
  - Uses upstream `tektite 0.1.2` POSIX/Linux systems primitives (`fd_*`, `proc_*`, `pty_*`, `tty_*`, `sys_unshare`, `sys_mount`, `sys_fuse_mount`, `sys_tun_open`, `sys_net_*`, `tls_*`, `net_udp_*`, `net_tcp_*`, `base64_*`, `crypto_sha1_buf`) with pure-`.tek` protocol code across the entire repository.

## [0.1.0] - 2026-12-20

### Added

- **Standalone `back9` Tektite workspace** (`tektite.toml`, `crates/back9-mux/`, `crates/back9-9p/`, `crates/back9-net/`, `bins/`):
  - Extracted `back9` from `tektite` into a standalone multi-binary Tektite repository shipping four static binaries: `fore`, `wedge`, `hook`, and `back9-stub`.
  - Built-in `--version`, `--help`, shell completions (`--completions bash|zsh|fish|nushell|powershell`), and manpage generation (`--manpage`) on all four CLIs.
- **`back9-mux` flow-controlled binary multiplexer** (`crates/back9-mux/src/lib.tek`):
  - Stream 0 prioritized control channel (resize, POSIX signals, exit status) that bypasses saturated data-stream credits, alongside `NineP`, `Stdio`, and `NetL3` streams.
- **`back9-9p` confined 9P2000.L providers** (`crates/back9-9p/src/lib.tek`):
  - LocalFS provider with `sys_resolve_beneath` root confinement for `fore` and read-only Nix store closure filtering for `wedge`.
- **`back9-net` userspace L3 & Kubernetes helpers** (`crates/back9-net/src/lib.tek`):
  - RFC 1071 verified IPv4/UDP framing, zero-`CAP_NET_ADMIN` userspace TCP/UDP egress roundtrips, RFC 6455 WebSocket framing, and Kubernetes `EphemeralContainers` patch builder.
- **Formal TLA+ verification** (`tla/Back9MuxFlowControl.tla`, `tla/Back9MuxFlowControl.cfg`, `tla/Back9MuxFlowControlBrokenOverflow.cfg`, `tla/Back9MuxFlowControlBrokenControlStarvation.cfg`, `scripts/verify-tla.sh`, `docs/VERIFICATION.md`):
  - Exhaustive `everystate` model checking of `CreditBounds`, `BoundedInflight`, `ClosedMeansEmpty`, and `ControlNeverStarved`, plus two mutation-kill configs verifying both credit-limit and Stream 0 bypass guards.
- **Reproducible Nix packaging, split CI, release pipeline, and VitePress docs** (`default.nix`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `.github/workflows/docs.yml`, `docs/`):
  - `pkgs.buildTektite` derivation (`nix-build -A pkg`) building static musl binaries on Linux and native binaries on `aarch64-darwin`.
  - Automated `tektite.toml` version-bump GitHub Releases (`x86_64-linux`, `aarch64-linux`, `aarch64-darwin`) with `SHA256SUMS.txt`, completions, manpages, and Cloudflare R2 `static.g7c.us/back9` mirroring.

### Fixed

- **Single command execution in `fore --local`** (`bins/fore.tek`):
  - Replaced duplicate `proc_exec_stdout` + `sys_pty_exec` invocations in `fore_run_local` with a single `proc_exec_code` call so passthrough commands with side effects execute once.
- **Typed empty-buffer return in `back9_build_verified_udp`** (`crates/back9-net/src/lib.tek`):
  - Return `bytes_new()` instead of raw `0` when IPv4 verification fails.
