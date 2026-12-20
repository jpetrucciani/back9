# `fore` — Remote Compute, Local Filesystem

`fore` exposes a confined local directory over `9P2000.L` (`v9fs`), negotiates a binary `back9-mux` session (`NineP` + `Stdio` + prioritized Stream 0 control), and executes a command cleanly.

::: info `v0.1.0` status
`--local` (confined `9P2000.L` + TCP `back9-mux` + single passthrough execution) and `--stub <path>` (live two-process `stdio` `back9-mux` handshake) are live today. Direct SSH `<target>` mode currently invokes `ssh -T -o BatchMode=yes <target> <cmd>`; full SSH-tunneled remote 9P mounting is in progress.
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

| Flag            | Short | Env           | Default | Description                                                                            |
| --------------- | ----- | ------------- | ------- | -------------------------------------------------------------------------------------- |
| `--mount <dir>` | `-m`  | `BACK9_MOUNT` | `$PWD`  | Local directory exposed over `9P2000.L`                                                |
| `--stub <path>` | `-s`  | `BACK9_STUB`  | `""`    | Path to local `back9-stub` binary for live stdio `back9-mux`                           |
| `--local`       | `-l`  | —             | `false` | Run in local loopback verification mode                                                |
| `<target>`      | —     | —             | `""`    | SSH target (e.g. `user@build-box`); requires `-- <cmd...>` (otherwise runs local mode) |
| `-- <cmd...>`   | —     | —             | —       | Command and arguments to execute                                                       |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Two-Process `stdio` `back9-mux` Handshake

Exercises the identical wire framing used over `ssh -T`:

```bash
fore --stub "$(command -v back9-stub)" --mount "$PWD"
# fore: live stdio back9-mux verified (fore:stdio:mount=...)
```

### Local Loopback Mode

Starts a confined `9P2000.L` server over `--mount`, verifies a TCP `back9-mux` handshake, and executes the passthrough command once:

```bash
fore --local --mount "$PWD" -- uname -a
```

### SSH Target

Uses your existing `~/.ssh/config` and `ssh-agent` (`ssh -T -o BatchMode=yes`):

```bash
fore user@build-box --mount "$PWD" -- nproc
```

## Confinement Guarantee

`back9-9p` validates every path against the mounted root via `sys_resolve_beneath` so path traversals (such as `../outside.txt`) and symlink escapes are rejected before reaching the host filesystem.
