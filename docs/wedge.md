# `wedge` — Hot-Inject `/nix/store` & `tekbox` Anywhere

`wedge` exposes a filtered, read-only subset of `/nix/store` plus [`tekbox`](https://tekbox.gemologic.dev) (130 built-in Unix applets & an injectable POSIX `sh`) over `9P2000.L` into any running **Kubernetes pod** (including literal `FROM scratch` / distroless containers), **Docker or Podman container**, or **bare Linux SSH host** — with zero image rebuilds and zero remote Nix installation.

::: tip End-to-end `wedge` works across Kubernetes, Docker/Podman, and SSH
`wedge k8s://<ns>/<pod>`, `wedge docker://<container>`, `wedge podman://<container>`, `wedge user@bare-box`, and local two-process mode (`wedge --stub <path>`) all run the same pure-`.tek` stack: default-on `tekbox` injection (`--no-tekbox` to opt out), auto-detected Kubernetes container name, smart `--pkg` / `$PATH` / `--nix` (`{ pkgs }: [...]`, `pkgs: [...]`, `buildEnv`, or `.nix` file) closure resolution, direct HTTPS/mTLS Kubernetes `EphemeralContainers` + RFC 6455 WebSocket (`v4.channel.k8s.io`) `/exec` (or `--kubectl`), direct `docker`/`podman` `cp`+`exec` with automatic `--sidecar` fallback for `--read-only` / `FROM scratch` containers, hardened single-connection SSH auto-bootstrap, and automatic Tier-2 `/dev/fuse` → Tier-3 zero-privilege `9P2000.L` closure materialization.
:::

## How It Works

Production containers built `FROM scratch` or distroless deliberately omit shells, `strace`, `tcpdump`, and `gdb`. Rebuilding and redeploying an image with debug tools destroys the live failure state. `wedge` borrows tools straight from your local `/nix/store` (and `tekbox`) into the running pod or bare SSH host — without exposing the rest of your store.

```text
  Local machine (wedge)                           K8s Pod / Docker / Podman / SSH (back9-stub)
  ┌─────────────────────────────┐                 ┌──────────────────────────────┐
  │ /nix/store (filtered to     │                 │ EphemeralContainer / docker  │
  │   requested closure ONLY)   │◄─── NineP ──────┤  podman / ssh -T sidecar     │
  │ + virtual tekbox (130 tools)│──── back9-mux ─►│ Tier-2 FUSE at /nix/store or │
  │ $KUBECONFIG / docker / ssh  │   (WS / stdio)  │   Tier-3 zero-priv 9P copy   │
  └─────────────────────────────┘                 └──────────────────────────────┘
```

1. **Inject `tekbox` by default (`--no-tekbox` to disable):** Running `wedge k8s://prod/api-0` with no command drops you straight into an interactive `tekbox sh` shell with 130 built-in Unix applets (`ls`, `cat`, `jq`, `sed`, `awk`, `tar`, `dig`, `nc`, `fd`, `ncdu`, `kill`, ...) — even inside a `FROM scratch` pod from a MacBook with no Nix installed (`tekbox` is auto-fetched and SHA-256-verified from `static.g7c.us/tekbox/latest` into `~/.cache/back9/`).
2. **Resolve any Nix tools cleanly:** Specify tools via `-p`/`--pkg` (bare `$PATH` names auto-`realpath`ed to `/nix/store`, store paths, or `nixpkgs#...` flakes), via `-N`/`--nix` (inline `{ pkgs }: [...]`, `pkgs: [...]`, `buildEnv`, or a `.nix` file), or omit tool flags entirely and let `wedge` auto-infer the closure from your command name after `--`.
3. **Strict closure filtering at the `9P2000.L` boundary:** `back9-9p` serves _only_ the requested transitive closure (plus virtual `tekbox` unless `--no-tekbox`). Sibling store entries return `ENOENT`, and all writes return `EROFS`.
4. **Zero-`/bin/sh`, native `/nix/store` execution:** The published `FROM scratch` `ghcr.io/jpetrucciani/back9-stub:v<version>` image pre-creates empty `/tmp` and `/nix/store` dirs so dynamically linked Nix binaries resolve natively inside `FROM scratch` pods with zero `/bin/sh` and zero `/bin/rm`. On unprivileged non-Nix SSH hosts or non-root containers where `/` is read-only, `back9-stub` mounts in `/tmp/back9-wedge-<pid>` and generates per-binary `ld-linux --library-path` wrappers under `/tmp/back9-wbin-<pid>` — leaving host `LD_LIBRARY_PATH` untouched so host binaries never clash with Nix's glibc.

## Usage

```bash
wedge [OPTIONS] [TARGET] [-- <COMMAND>...]
```

- **Kubernetes pod:** `k8s://<ns>/<pod>` or `k8s://<pod>` (defaults to `default` namespace; `<ns>/<pod>` also accepted)
- **Docker / Podman container:** `docker://<container>` or `podman://<container>` (direct `cp`+`exec` inside the container's own namespaces, automatically falling back to `--sidecar` if rootfs is `--read-only` or missing `/tmp`)
- **SSH host:** `ssh://<user@host>`, `user@host`, or any `~/.ssh/config` host alias

## Options

| Flag                   | Short | Env                | Default                                          | Description                                                                       |
| ---------------------- | ----- | ------------------ | ------------------------------------------------ | --------------------------------------------------------------------------------- |
| `--pkg <specs>`        | `-p`  | —                  | `""`                                             | Comma-separated tools (`$PATH` names, store paths, or `nixpkgs#...` installables) |
| `--nix <expr-or-file>` | `-N`  | —                  | `""`                                             | Nix expr (`{ pkgs }: [...]`, `pkgs: [...]`, `buildEnv`) or `.nix` file            |
| `--closure <spec>`     | `-C`  | —                  | `""`                                             | Alias for `--pkg`                                                                 |
| `--store <dir>`        | `-s`  | `BACK9_STORE`      | `/nix/store`                                     | Local Nix store root directory                                                    |
| `--no-tekbox`          | `-T`  | —                  | `false`                                          | Disable automatic `tekbox` (130-applet toolkit & shell) injection                 |
| `--tekbox-bin <path>`  | `-B`  | `BACK9_TEKBOX_BIN` | `""`                                             | Path to local Linux static `tekbox` binary (auto-cached if empty)                 |
| `--arch <system>`      | `-a`  | —                  | auto-detected (`x86_64-linux` / `aarch64-linux`) | Target Linux arch for auto-fetched `tekbox`/`back9-stub`                          |
| `--stub <path>`        | `-S`  | `BACK9_STUB`       | `""`                                             | Path to local `back9-stub` binary for live two-process stdio mux                  |
| `--remote-stub <path>` | `-R`  | —                  | `""`                                             | Path to `back9-stub` on remote SSH target (auto-bootstrapped if empty)            |
| `--push-stub <path>`   | `-P`  | —                  | `""`                                             | Upload/inject a local Linux `back9-stub` over SSH or `docker`/`podman cp`         |
| `--materialize <dir>`  | `-M`  | —                  | `""`                                             | Local Tier-3 zero-privilege destination directory                                 |
| `--container <name>`   | `-c`  | `BACK9_CONTAINER`  | auto-detected                                    | Target Kubernetes container name (auto-detected from pod spec if empty)           |
| `--image <ref>`        | `-i`  | —                  | `ghcr.io/jpetrucciani/back9-stub:v0.2.2`         | Sidecar / EphemeralContainer image containing `/back9-stub`                       |
| `--ephemeral <name>`   | `-e`  | —                  | `""`                                             | Attach to an already-running ephemeral container name                             |
| `--kubeconfig <path>`  | `-k`  | —                  | `$KUBECONFIG` / `~/.kube/config`                 | Path to kubeconfig file                                                           |
| `--kubectl`            | `-K`  | —                  | `false`                                          | Use `kubectl exec -i` transport instead of direct TLS WebSocket                   |
| `--sidecar`            | `-D`  | —                  | `false`                                          | Force sidecar container (`docker/podman run --pid=container:... --network=...`)   |
| `--tier3`              | `-3`  | —                  | `false`                                          | Force Tier-3 zero-privilege 9P closure materialization on `back9-stub`            |
| `--tty`                | `-t`  | —                  | `false`                                          | Allocate a remote PTY with raw-mode passthrough and `SIGWINCH` resize             |
| `--local`              | `-l`  | —                  | `false`                                          | Run in local verification mode                                                    |
| `<target>`             | —     | —                  | `""`                                             | `k8s://<ns>/<pod>`, `docker://<c>`, `podman://<c>`, or `[ssh://]user@host`        |
| `-- <cmd...>`          | —     | —                  | `tekbox sh`                                      | Command to execute remotely after `--` (defaults to interactive `tekbox sh`)      |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Drop Straight Into a `FROM scratch` Pod (`tekbox sh`)

```bash
# Zero flags — auto-detects container, injects tekbox (130 applets), opens interactive `tekbox sh`:
wedge k8s://prod/web-0

# Same thing with extra Nix debugging tools on PATH:
wedge k8s://prod/web-0 -p strace,tcpdump,jq
wedge k8s://prod/web-0 --nix '{ pkgs }: [ pkgs.strace pkgs.tcpdump pkgs.gdb ]'
```

### Docker & Podman Containers (`docker://` and `podman://`)

```bash
# Drop into interactive `tekbox sh` inside a running Docker or Podman container:
wedge docker://my-api
wedge podman://my-worker -p strace,jq,tcpdump

# One-shot Nix tool inside an Alpine/Ubuntu/distroless container (auto-cleans /nix/store on exit):
wedge docker://my-api -- jq . /app/config.json

# Hardened `--read-only` or `FROM scratch` container (auto-falls back to sidecar, or pass --sidecar):
wedge docker://locked-down-app --sidecar -p strace -- strace -p 1
```

### One-Shot Command (Auto-Infers Closure From `$PATH`)

```bash
# Auto-finds `strace` on local $PATH -> realpath -> /nix/store closure, runs inside the pod:
wedge k8s://prod/web-0 -- strace -p 1

# Bring local ripgrep to a bare Ubuntu/Alpine/RHEL SSH host (no Nix installed there):
wedge user@bare-ubuntu -- rg "ERROR" /var/log/
wedge -t bare-ubuntu --nix ./debug-tools.nix
```

### Custom Nix Expression or `.nix` File (`--nix`)

`--nix` accepts `{ pkgs }: [...]`, `pkgs: [...]`, a single derivation (e.g. `pkgs.buildEnv`), or a `.nix` file path:

```bash
wedge k8s://prod/api-0 --nix '{ pkgs }: [ pkgs.strace pkgs.jq pkgs.sqlite ]'
wedge k8s://prod/api-0 --nix 'pkgs: pkgs.buildEnv { name = "dbg"; paths = [ pkgs.strace pkgs.jq ]; }'
wedge user@bare-box --nix ./debug-tools.nix
```

### Local Two-Process Verification (`--stub`)

```bash
# Interactive tekbox sh over local two-process 9P2000.L:
wedge --stub "$(command -v back9-stub)"

# Auto-infer `jq` from $PATH without tekbox:
wedge --stub "$(command -v back9-stub)" --no-tekbox -- jq --version

# Force Tier-3 zero-privilege 9P materialization (simulates FROM scratch pods):
wedge --stub "$(command -v back9-stub)" --tier3 -p jq -- jq --version
```
