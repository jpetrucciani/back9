# Changelog

All notable changes to `back9` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
