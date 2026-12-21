# `back9-stub` — Tiny Static Remote Sidecar

`back9-stub` is a self-contained static binary (**~1.1 MiB** stripped on `x86_64-linux`) designed to run on remote SSH hosts, inside Docker/Podman containers, or inside literal `FROM scratch` / distroless Kubernetes pods with zero open listening ports, zero background daemon, and zero `/bin/sh` dependency across all five modes (including `fore` when falling back to Tier 3). Multi-arch (`linux/amd64`, `linux/arm64`) `FROM scratch` OCI images are published at `ghcr.io/jpetrucciani/back9-stub`.

## How It Works

Instead of shipping five separate remote agents for `fore`, `wedge`, `hook`, `chip`, and `slice`, `back9` puts the entire remote side into one tiny static binary with zero runtime dependencies (no glibc, no `/bin/sh`, no `/bin/mount`).

```text
  stdin / stdout (from ssh -T, docker/podman, K8s WebSocket /exec, or local --stub)
                           │
                           ▼
             ┌───────────────────────────┐
             │  back9-stub (--stdio)     │
             │  binary back9-mux server  │
             └───────┬───────────┬───────┘
                     │           │
       ┌─────────────┘           └─────────────┐
       ▼                                       ▼
  Stream 0 Control                       Data Streams (1..N)
  • Handshake & capability probe         • fore:  9P2000.L mount (Tier 1/2/3) + Stdio
  • SIGWINCH / POSIX signals / Exit      • wedge: read-only /nix/store closure + tekbox
                                         • hook:  userspace TCP/UDP NetL3 egress
                                         • chip:  confined 9P2000.L server (--ro optional)
                                         • slice: TCP/HTTP intercept & mirror proxy
```

1. **Zero ports, zero daemon:** In `--stdio` mode, `back9-stub` speaks binary `back9-mux` directly over `stdin` and `stdout` — serving both live `fore` FUSE+9P sessions (`ControlOp::ExecReq`) and handshake roundtrips. Its lifetime is strictly tied to the parent `ssh -T` or Kubernetes `/exec` connection — when the pipe closes, `back9-stub` unmounts its private namespace and exits cleanly.
2. **One binary, five modes:** `--mode fore|wedge|hook|chip|slice` (or `BACK9_MODE`) selects the active role while reusing the same `back9-mux`, `back9-9p`, `back9-fuse`, and `back9-net` wire machinery.
3. **Graceful mount-tier fallback:** Rather than failing when a container drops `CAP_SYS_ADMIN` or lacks kernel `v9fs`, `back9-stub` probes host capabilities at startup and negotiates down from Tier 1 (`unshare` + `mount(2)` `9p`) to Tier 2 (`/dev/fuse`) to Tier 3 (zero-privilege closure materialization into writable storage).

## Usage

```bash
back9-stub [OPTIONS]
```

## Options

| Flag            | Short | Env          | Default | Description                                                                        |
| --------------- | ----- | ------------ | ------- | ---------------------------------------------------------------------------------- |
| `--mode <mode>` | `-m`  | `BACK9_MODE` | `fore`  | Operating mode (`fore`, `wedge`, `hook`, `chip`, `slice`)                          |
| `--root <dir>`  | `-r`  | —            | `$PWD`  | Root directory to serve                                                            |
| `--stdio`       | `-s`  | —            | `false` | Serve binary `back9-mux` directly on `stdin`/`stdout`                              |
| `--hold`        | `-H`  | —            | `false` | Stay alive as an idle EphemeralContainer PID 1 until `SIGINT`/`SIGTERM`            |
| `--tier3`       | `-3`  | —            | `false` | Force Tier-3 zero-privilege `9P2000.L` materialization in `fore` and `wedge` modes |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Capability & Mount-Tier Auto-Negotiation

Running `back9-stub` without `--stdio` probes kernel/sandbox capabilities and prints the negotiated mount tier:

```bash
back9-stub --mode fore
# back9-stub: ready (modes: fore, wedge, hook, chip, slice; active=fore, pid=..., mount_tier=2, root=...)
```

| Tier       | Value          | Mechanism                                                           | Requirements                                          |
| ---------- | -------------- | ------------------------------------------------------------------- | ----------------------------------------------------- |
| **Tier 1** | `mount_tier=1` | Direct Linux `unshare(CLONE_NEWNS)` + `mount(2)` (`9p`, `trans=fd`) | Kernel `v9fs` + mount namespace (no `/bin/mount`)     |
| **Tier 2** | `mount_tier=2` | Userspace `/dev/fuse` loop                                          | `/dev/fuse` (no `CAP_SYS_ADMIN` or `v9fs`)            |
| **Tier 3** | `mount_tier=3` | Zero-privilege closure materialization into writable storage        | Writable directory only (works inside `FROM scratch`) |
