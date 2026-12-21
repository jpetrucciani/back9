# `fore` — Remote Compute, Local Filesystem

`fore` exposes a confined local directory over `9P2000.L` (`v9fs`), negotiates a binary `back9-mux` session (`NineP` + `Stdio` + prioritized Stream 0 control), and executes a command cleanly.

::: tip End-to-end `fore` is live
`fore <target> --mount "$PWD" -- <cmd...>` and two-process local mode (`fore --stub <path> --mount "$PWD" -- <cmd...>`) both run the full pure-`.tek` stack: confined writable `9P2000.L` over binary `back9-mux`, rootless Linux `/dev/fuse` 7.x mounting inside a private user+mount namespace (`CLONE_NEWUSER|CLONE_NEWNS`, zero `fusermount3`), interactive PTY (`-t`/`--tty`) with `SIGWINCH` resize and `SIGINT`/`SIGTERM` forwarding, and automatic remote `back9-stub` bootstrap over `ssh`.
:::

## How It Works

Instead of syncing files back and forth with `rsync`, Mutagen, or remote-editor plugins, `fore` inverts the model: your editor and git repo stay local, while the remote machine mounts your local directory on demand for the duration of one command.

```text
  Local machine (fore)                            Remote host (back9-stub --stdio)
  ┌─────────────────────────────┐                 ┌──────────────────────────────┐
  │ $PWD (confined via          │                 │ Mounted /mnt/back9           │
  │   sys_resolve_beneath)      │◄─── NineP ──────┤  (Tier 1 v9fs / Tier 2 FUSE) │
  │ Local TTY & POSIX signals   │──── Stream 0 ──►│ Remote build / GPU command   │
  │ Stdin / Stdout              │◄─── Stdio ─────►│   (exits cleanly on EOF/sig) │
  └─────────────────────────────┘   back9-mux     └──────────────────────────────┘
                                  over ssh -T
```

1. **Serve `$PWD` over confined `9P2000.L`:** `fore` starts a `back9-9p` `LocalFS` server rooted at `--mount` (defaulting to `$PWD`). Every lookup is checked with `sys_resolve_beneath` so the remote process cannot traverse outside the mounted directory via `..` or symlinks.
2. **Multiplex over a single pipe (`back9-mux`):** `fore` carries three logical streams over one binary transport (a live `stdio` pipe to `back9-stub --stdio`, `ssh -T`, or loopback TCP): `NineP` (filesystem I/O), `Stdio` (command input/output), and prioritized **Stream 0** (handshake, `SIGWINCH` terminal geometry, `SIGINT`/`SIGTERM`, and exit code).
3. **Never starve Ctrl-C or resize:** Because Stream 0 bypasses data-stream flow-control credits (formally verified in [VERIFICATION](/VERIFICATION)), heavy remote compilation I/O over `NineP` can never block signals or terminal resize frames.
4. **Zero remote footprint:** Authentication uses your existing `~/.ssh/config`, `ssh-agent`, and `ProxyJump`, with no daemon or listening port left behind on the build box.

## Usage

```bash
fore [OPTIONS] [TARGET] [-- <COMMAND>...]
```

## Options

| Flag                   | Short | Env           | Default | Description                                                                                  |
| ---------------------- | ----- | ------------- | ------- | -------------------------------------------------------------------------------------------- |
| `--mount <dir>`        | `-m`  | `BACK9_MOUNT` | `$PWD`  | Local directory exposed over writable `9P2000.L`                                             |
| `--stub <path>`        | `-s`  | `BACK9_STUB`  | `""`    | Path to local `back9-stub` binary for live two-process stdio `back9-mux` + FUSE execution    |
| `--remote-stub <path>` | `-R`  | —             | `""`    | Path to `back9-stub` on remote SSH target (auto-bootstrapped with SHA-256 check if omitted)  |
| `--push-stub <path>`   | `-P`  | —             | `""`    | Upload a local Linux `back9-stub` over SSH stdin (for air-gapped hosts or unreleased builds) |
| `--tty`                | `-t`  | —             | `false` | Allocate a remote PTY with raw-mode passthrough and `SIGWINCH` resize (like `ssh -t`)        |
| `--local`              | `-l`  | —             | `false` | Run in local loopback verification mode                                                      |
| `<target>`             | —     | —             | `""`    | SSH target (e.g. `user@build-box`); requires `-- <cmd...>` (otherwise runs local mode)       |
| `-- <cmd...>`          | —     | —             | —       | Command and arguments to execute                                                             |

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

## Confinement Guarantee

`back9-9p` validates every path against the mounted root via `sys_resolve_beneath` so path traversals (such as `../outside.txt`) and symlink escapes are rejected before reaching the host filesystem.
