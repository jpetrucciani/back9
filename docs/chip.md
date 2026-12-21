# `chip` — Mount a Remote Pod, Container, or SSH Directory Locally

`chip` is the exact mirror of [`fore`](/fore): instead of exposing your local directory to a remote host, `chip` mounts a directory from a running **Kubernetes pod** (including literal `FROM scratch` / distroless containers), **Docker or Podman container**, or **SSH host** straight onto your local machine over confined `9P2000.L` + rootless Linux `/dev/fuse` — or pulls it cleanly with `--pull` (zero `tar`, zero `kubectl cp`, works on macOS and Linux).

::: tip End-to-end `chip` is live across Kubernetes, Docker/Podman, SSH, and local `--stub`
`chip` reuses `back9-9p`, `back9-fuse`, `back9-net`, and `back9-stub --mode chip --stdio` so you can run your local `rg`, `sqlite3`, `jq`, `vim`, or Python scripts directly against a live remote pod or container filesystem — with zero root privileges, zero `fusermount3`, and optional `--ro` read-only protection.
:::

## How It Works

`kubectl cp` shells out to `tar` inside the target container — which fails completely on `FROM scratch` and distroless images, and forces full tarball copies to inspect a single log or SQLite database. `chip` runs a tiny `9P2000.L` server inside `back9-stub --mode chip --stdio` and bridges it into a private rootless FUSE mount on your workstation.

```text
  Local machine (chip)                             K8s Pod / Docker / Podman / SSH (back9-stub)
  ┌─────────────────────────────┐                 ┌──────────────────────────────┐
  │ Rootless CLONE_NEWUSER +    │                 │ EphemeralContainer / docker  │
  │   /dev/fuse (or --pull)     │──── NineP ─────►│   podman / ssh -T sidecar    │
  │ Local rg / sqlite3 / $SHELL │◄─── back9-mux ──┤ Confined 9P2000.L server     │
  │   inside mounted remote dir │   (WS / stdio)  │   (--ro optional, /proc/1/…) │
  └─────────────────────────────┘                 └──────────────────────────────┘
```

1. **Zero `tar`, works on `FROM scratch` pods:** Inside a Kubernetes `EphemeralContainer` or Docker `--sidecar` sharing the target container's PID namespace, `back9-stub --mode chip` automatically resolves `/proc/1/root<path>` so even a `FROM scratch` container's filesystem is readable directly over `9P2000.L`.
2. **Rootless local FUSE (Linux):** `chip` enters a private `CLONE_NEWUSER|CLONE_NEWNS` mount namespace locally and mounts `/dev/fuse` with zero root and zero `fusermount3`. When your command or shell exits, the mount disappears automatically — zero stale mounts left behind.
3. **Zero-FUSE `--pull` snapshot (Linux & macOS):** Pass `--pull <local-dir>` to stream the remote directory tree over `9P2000.L` directly to disk without FUSE or `tar` — works on macOS and FUSE-less CI sandboxes.
4. **Read-only safety (`--ro`):** Enforce read-only access at the remote `9P2000.L` server boundary (`EROFS` on any write/mkdir/unlink) when inspecting live production pods or PVCs.

## Usage

```bash
chip [OPTIONS] [TARGET[:REMOTE_PATH]] [-- <COMMAND>...]
```

- **Kubernetes pod:** `k8s://<ns>/<pod>[:<path>]` or `k8s://<pod>[:<path>]`
- **Docker / Podman container:** `docker://<container>[:<path>]` or `podman://<container>[:<path>]`
- **SSH host:** `[ssh://]<user@host>[:<path>]`

## Options

| Flag                   | Short | Env               | Default                                  | Description                                                               |
| ---------------------- | ----- | ----------------- | ---------------------------------------- | ------------------------------------------------------------------------- |
| `--remote-root <path>` | `-r`  | —                 | `:path` suffix (`/` or `.`)              | Remote directory path to mount (overrides `:path` suffix)                 |
| `--mount <dir>`        | `-m`  | —                 | `/tmp/back9-chip-<pid>`                  | Local mountpoint directory                                                |
| `--ro`                 | `-R`  | —                 | `false`                                  | Mount remote directory read-only (`EROFS` on writes)                      |
| `--pull <dir>`         | `-o`  | —                 | `""`                                     | Pull remote directory tree over `9P2000.L` without FUSE (macOS & Linux)   |
| `--stub <path>`        | `-S`  | `BACK9_STUB`      | `""`                                     | Path to local `back9-stub` binary for live two-process mode               |
| `--remote-stub <path>` | `-B`  | —                 | `""`                                     | Path to `back9-stub` on remote SSH target (auto-bootstrapped if empty)    |
| `--push-stub <path>`   | `-P`  | —                 | `""`                                     | Upload/inject a local Linux `back9-stub` over SSH or `docker`/`podman cp` |
| `--arch <system>`      | `-a`  | —                 | auto-detected                            | Target Linux arch (`x86_64-linux` or `aarch64-linux`)                     |
| `--container <name>`   | `-c`  | `BACK9_CONTAINER` | auto-detected                            | Target Kubernetes container name (auto-detected from pod spec if empty)   |
| `--image <ref>`        | `-i`  | —                 | `ghcr.io/jpetrucciani/back9-stub:v0.2.3` | Sidecar / EphemeralContainer image containing `/back9-stub`               |
| `--ephemeral <name>`   | `-e`  | —                 | `""`                                     | Attach to an already-running ephemeral container name                     |
| `--kubeconfig <path>`  | `-k`  | —                 | `$KUBECONFIG` / `~/.kube/config`         | Path to kubeconfig file                                                   |
| `--kubectl`            | `-K`  | —                 | `false`                                  | Use `kubectl exec -i` transport instead of direct TLS WebSocket           |
| `--sidecar`            | `-D`  | —                 | `false`                                  | Force sidecar container (`docker/podman run --pid=container:...`)         |
| `--tty`                | `-t`  | —                 | `false`                                  | Allocate an interactive PTY for the local command                         |
| `<target>`             | —     | —                 | `""`                                     | `k8s://<ns>/<pod>[:<path>]`, `docker://<c>[:<path>]`, `podman://`, or SSH |
| `-- <cmd...>`          | —     | —                 | `$SHELL` / `/bin/sh`                     | Local command to run with `$PWD` inside the mounted remote directory      |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Search Logs or Query a SQLite DB Inside a Live Pod (Read-Only)

```bash
# Run local ripgrep over a FROM scratch pod's /var/log (read-only):
chip --ro k8s://prod/api-0:/var/log -- rg "timeout" .

# Query a live SQLite database on a pod's PVC with local sqlite3:
chip --ro k8s://prod/worker-0:/data -- sqlite3 jobs.db "SELECT status, count(*) FROM jobs GROUP BY status;"
```

### Edit or Inspect a Running Docker / Podman Container Locally

```bash
# Open your local shell directly inside a container's /app directory:
chip docker://my-api:/app

# Run local diff or rg against a container's /etc:
chip --ro podman://my-worker:/etc -- ls -la
```

### Pull Files From a `FROM scratch` Pod (Works on macOS Too — Zero `tar`)

```bash
chip k8s://prod/api-0:/var/log/app --pull ./prod-logs
```

### Local Two-Process Verification (`--stub`)

```bash
mkdir -p /tmp/chip-src && echo "hello-chip" > /tmp/chip-src/a.txt
chip --stub "$(command -v back9-stub)" --remote-root /tmp/chip-src -- sh -c 'cat a.txt && echo edited > b.txt'
cat /tmp/chip-src/b.txt
```
