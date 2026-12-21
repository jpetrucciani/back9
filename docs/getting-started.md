# Getting Started

`back9` ships eight standalone binaries built from a single [Tektite](https://github.com/jpetrucciani/tektite) workspace:

- [`fore`](/fore) — remote compute over your local filesystem across SSH, K8s pods, and Docker/Podman (~2.5 MiB)
- [`wedge`](/wedge) — `/nix/store` & `tekbox` injection into Kubernetes pods, Docker/Podman containers, or bare Linux SSH hosts (~2.5 MiB)
- [`hook`](/hook) — single-command remote `/net` borrowing (~2.4 MiB, with built-in `tun0` + SSH/K8s transports)
- [`chip`](/chip) — mount any remote pod, Docker/Podman container, or SSH directory locally over `9P2000.L` (~2.4 MiB, FUSE or `--pull`)
- [`slice`](/slice) — intercept or mirror inbound TCP/HTTP traffic from a pod, container, or SSH host to `localhost` (~2.3 MiB)
- [`fairway`](/fairway) — mount a Kubernetes cluster/namespace as a Plan 9-style rootless FUSE tree or `--snapshot` (~2.3 MiB)
- [`scramble`](/scramble) — selector-wide multi-pod & container fan-out for `ps`, `logs -f`, and `exec` (~2.3 MiB)
- [`back9-stub`](/back9-stub) — tiny static remote sidecar (`--mode fore|wedge|hook|chip|slice`, `--stdio`, ~1.1 MiB)

## Install Prebuilt Releases

Prebuilt archives (`back9-vX.Y.Z-<system>.tar.gz`, bundling all eight binaries, shell completions, and manpages), standalone binaries, and `SHA256SUMS.txt` are published for `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`:

- **GitHub Releases:** [github.com/jpetrucciani/back9/releases](https://github.com/jpetrucciani/back9/releases)
- **Static binary mirror:** `https://static.g7c.us/back9/<version>/bin/<system>/<bin>` (with `/back9/latest` pointing to the current release)
- **Container image (`FROM scratch`, `linux/amd64` + `linux/arm64`):** `ghcr.io/jpetrucciani/back9-stub:v<version>` (used by `fore`, `wedge`, `hook`, `chip`, and `slice` K8s/container sidecars)

```bash
# Example: fetch the latest `fore` binary and verify its SHA-256
SYS="x86_64-linux" # or aarch64-linux, aarch64-darwin
VER="$(curl -fsSL https://static.g7c.us/back9/latest)"
curl -fsSLO "https://static.g7c.us/back9/${VER}/bin/${SYS}/fore"
curl -fsSLO "https://static.g7c.us/back9/${VER}/bin/${SYS}/fore.sha256"
sha256sum -c fore.sha256 # on macOS: shasum -a 256 -c fore.sha256
chmod +x fore
```

## Build with Nix (`pkgs.buildTektite`)

The pinned [default.nix](../default.nix) exposes a reproducible `pkg` derivation (~18 MB single-path closure on Linux) that runs `tektite test .`, builds all eight binaries (100% static musl ELFs on Linux; native Mach-O on `aarch64-darwin`), and runs install checks:

```bash
nix-build -A pkg
export PATH="$PWD/result/bin:$PATH"
```

## Build Directly with Tektite

Inside the pinned dev shell (`direnv allow` or `nix-shell`; omit `--static` on `aarch64-darwin`):

```bash
tektite build --release --static --bin back9-stub . -o target/release/back9-stub
tektite build --release --static --bin fore       . -o target/release/fore
tektite build --release --static --bin wedge      . -o target/release/wedge
tektite build --release --static --bin hook       . -o target/release/hook
tektite build --release --static --bin chip       . -o target/release/chip
tektite build --release --static --bin slice      . -o target/release/slice
tektite build --release --static --bin fairway    . -o target/release/fairway
tektite build --release --static --bin scramble   . -o target/release/scramble
export PATH="$PWD/target/release:$PATH"
```

Verify static linkage on Linux:

```bash
file target/release/*
ldd target/release/fore
# Not a valid dynamic program
```

## Verify Your Build

With the built binaries on `PATH`, run a capability probe and a live two-process `stdio` `back9-mux` handshake:

```bash
back9-stub --mode fore
fore --stub "$(command -v back9-stub)" --mount "$PWD"
```

## Run Tests, Doctests & TLA+ Verification

```bash
tektite test .
tektite test --doc .
./scripts/verify-tla.sh
```

## Shared CLI Flags, Completions, Manpages & MCP

Every binary in `back9` supports:

- `-h`, `--help` — print usage and flags
- `-V`, `--version` — print version
- `--completions <shell>` — generate completions for `bash`, `zsh`, `fish`, `nushell`, or `powershell`
- `--manpage` — print a `roff` manpage
- `--mcp-serve` — run as a JSON-RPC 2.0 MCP tool server over `stdio`

```bash
fore --completions zsh  > _fore
fore --completions bash > fore.bash
fore --completions fish > fore.fish
fore --manpage          > fore.1
```

Release archives on GitHub Releases bundle pre-generated completions and manpages for all eight binaries under `share/`.
