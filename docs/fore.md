# `fore` — Remote Compute, Local Filesystem

`fore` exposes a confined local directory over `9P2000.L` (`v9fs`), negotiates a binary `back9-mux` session (`NineP` + `Stdio` + prioritized Stream 0 control), and executes a command cleanly.

::: tip End-to-end `fore` is live across SSH, Kubernetes pods, and Docker/Podman containers
`fore <target> --mount "$PWD" -- <cmd...>` supports `[ssh://]user@host`, `k8s://<ns>/<pod>`, `docker://<container>`, `podman://<container>`, and local `--stub` mode — running confined writable `9P2000.L` over binary `back9-mux`, rootless Linux `/dev/fuse` 7.x mounting (with automatic Tier-3 9P materialization inside FUSE-less containers and `FROM scratch` pods), interactive PTY (`-t`/`--tty`), and hardened single-connection SSH auto-bootstrap.
:::

## How It Works

Instead of syncing files back and forth with `rsync`, Mutagen, or remote-editor plugins, `fore` inverts the model: your editor and git repo stay local, while the remote machine mounts your local directory on demand for the duration of one command.

```text
  Local machine (fore)                            SSH / K8s Pod / Docker / Podman (back9-stub)
  ┌─────────────────────────────┐                 ┌──────────────────────────────┐
  │ $PWD (confined via          │                 │ Mounted /tmp/back9-<pid>     │
  │   sys_resolve_beneath)      │◄─── NineP ──────┤  (Tier 2 FUSE or Tier 3 9P)  │
  │ Local TTY & POSIX signals   │──── Stream 0 ──►│ Remote build / GPU / pod cmd │
  │ Stdin / Stdout              │◄─── Stdio ─────►│   (exits cleanly on EOF/sig) │
  └─────────────────────────────┘   back9-mux     └──────────────────────────────┘
                             over ssh / k8s / docker
```

1. **Serve `$PWD` over confined `9P2000.L`:** `fore` starts a `back9-9p` `LocalFS` server rooted at `--mount` (defaulting to `$PWD`). Every lookup is checked with `sys_resolve_beneath` so the remote process cannot traverse outside the mounted directory via `..` or symlinks.
2. **Multiplex over a single pipe (`back9-mux`):** `fore` carries three logical streams over one binary transport (`ssh -T`, Kubernetes mTLS WebSocket `/exec`, `docker`/`podman`, or a local `--stub` pipe): `NineP` (filesystem I/O), `Stdio` (command input/output), and prioritized **Stream 0** (handshake, `SIGWINCH` terminal geometry, `SIGINT`/`SIGTERM`, and exit code).
3. **Never starve Ctrl-C or resize:** Because Stream 0 bypasses data-stream flow-control credits (formally verified in [VERIFICATION](/VERIFICATION)), heavy remote compilation I/O over `NineP` can never block signals or terminal resize frames.
4. **Zero remote footprint:** SSH targets use your existing `~/.ssh/config`, `ssh-agent`, and `ProxyJump`; Kubernetes and Docker/Podman targets attach ephemeral/sidecar execution and automatically fall back to Tier-3 9P materialization when `/dev/fuse` is absent — leaving no daemon or listening port behind.

## Usage

```bash
fore [OPTIONS] [TARGET] [-- <COMMAND>...]
```

## Options

| Flag                   | Short | Env               | Default                                  | Description                                                                                 |
| ---------------------- | ----- | ----------------- | ---------------------------------------- | ------------------------------------------------------------------------------------------- |
| `--mount <dir>`        | `-m`  | `BACK9_MOUNT`     | `$PWD`                                   | Local directory exposed over writable `9P2000.L`                                            |
| `--stub <path>`        | `-s`  | `BACK9_STUB`      | `""`                                     | Path to local `back9-stub` binary for live two-process stdio `back9-mux` + FUSE execution   |
| `--remote-stub <path>` | `-R`  | —                 | `""`                                     | Path to `back9-stub` on remote SSH target (auto-bootstrapped with SHA-256 check if omitted) |
| `--push-stub <path>`   | `-P`  | —                 | `""`                                     | Upload/inject a local Linux `back9-stub` over SSH or `docker`/`podman cp`                   |
| `--arch <system>`      | `-a`  | —                 | auto-detected                            | Target Linux arch for auto-fetched `back9-stub` (`x86_64-linux` or `aarch64-linux`)         |
| `--container <name>`   | `-c`  | `BACK9_CONTAINER` | auto-detected                            | Target Kubernetes container name (auto-detected from pod spec if empty)                     |
| `--image <ref>`        | `-i`  | —                 | `ghcr.io/jpetrucciani/back9-stub:v0.2.3` | Sidecar / EphemeralContainer image containing `/back9-stub`                                 |
| `--ephemeral <name>`   | `-e`  | —                 | `""`                                     | Attach to an already-running ephemeral container name                                       |
| `--kubeconfig <path>`  | `-k`  | —                 | `$KUBECONFIG` / `~/.kube/config`         | Path to kubeconfig file                                                                     |
| `--kubectl`            | `-K`  | —                 | `false`                                  | Use `kubectl exec -i` transport instead of direct TLS WebSocket                             |
| `--sidecar`            | `-D`  | —                 | `false`                                  | Force sidecar container (`docker/podman run --pid=container:... --network=...`)             |
| `--tier3`              | `-3`  | —                 | `false`                                  | Force Tier-3 zero-privilege 9P materialization on `back9-stub`                              |
| `--tty`                | `-t`  | —                 | `false`                                  | Allocate a remote PTY with raw-mode passthrough and `SIGWINCH` resize (like `ssh -t`)       |
| `--local`              | `-l`  | —                 | `false`                                  | Run in local loopback verification mode                                                     |
| `<target>`             | —     | —                 | `""`                                     | `[ssh://]user@host`, `k8s://<ns>/<pod>`, `docker://<c>`, or `podman://<c>`                  |
| `-- <cmd...>`          | —     | —                 | —                                        | Command and arguments to execute                                                            |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Two-Process Local FUSE + `stdio` `back9-mux`

Exercises the identical wire framing, writable `9P2000.L` server, and rootless `/dev/fuse` mount used over `ssh -T`:

```bash
# Handshake only:
fore --stub "$(command -v back9-stub)" --mount "$PWD"
# fore: live stdio back9-mux verified (fore:stdio:mount=...)

# Execute a command inside the live rootless FUSE mount of $PWD:
fore --stub "$(command -v back9-stub)" --mount "$PWD" -- sh -c 'pwd && ls -la'
```

### SSH Target (Remote CPU / GPU Box)

Uses your existing `~/.ssh/config` and `ssh-agent` (`ssh -T -o BatchMode=yes`) in a single SSH connection: checks `PATH` for a matching `back9-stub`, otherwise downloads and SHA-256-verifies `back9-stub` into `~/.cache/back9/back9-stub-<ver>` (or streams a local binary with `--push-stub`), mounts your local `--mount` directory via `/dev/fuse`, and streams stdout/stderr/PTY back locally:

```bash
fore user@gpu-box --mount "$PWD" -- nvidia-smi
fore user@build-box --mount "$PWD" -- cargo build --release
fore --tty user@gpu-box --mount "$PWD" -- bash
fore user@airgapped-box --push-stub ./result/bin/back9-stub --mount "$PWD" -- make
```

### Kubernetes Pod & Docker / Podman Targets (`k8s://`, `docker://`, `podman://`)

Run your local build or script directly inside a Kubernetes pod's ServiceAccount, mounted secrets, and cluster network — or inside a running Docker/Podman container — with zero image rebuild/push cycles (automatically falling back to Tier-3 9P materialization when `/dev/fuse` isn't exposed):

```bash
# Run a locally compiled binary inside a staging K8s pod's runtime context:
fore k8s://staging/api-0 --mount "$PWD" -- ./target/release/my-app

# Run local scripts inside a running Docker or Podman container:
fore docker://my-worker --mount "$PWD" -- python3 check.py
fore podman://my-worker --mount "$PWD" -- ./verify.sh
```

## Confinement Guarantee

`back9-9p` validates every path against the mounted root via `sys_resolve_beneath` so path traversals (such as `../outside.txt`) and symlink escapes are rejected before reaching the host filesystem.
