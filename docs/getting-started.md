# Getting Started

`back9` ships four standalone binaries built from a single [Tektite](https://github.com/jpetrucciani/tektite) workspace:

- [`fore`](/fore) — remote compute over your local filesystem (~958 KiB static Linux ELF)
- [`wedge`](/wedge) — `/nix/store` closure injection into Kubernetes pods (~2.5 MiB, with built-in TLS 1.3/mTLS K8s client)
- [`hook`](/hook) — single-command remote `/net` borrowing (~2.4 MiB, with built-in `tun0` + SSH/K8s transports)
- [`back9-stub`](/back9-stub) — tiny static remote sidecar (`--mode fore|wedge|hook`, `--stdio`, ~982 KiB)

## Install Prebuilt Releases

Prebuilt archives (`back9-vX.Y.Z-<system>.tar.gz`, bundling all four binaries, shell completions, and manpages), standalone binaries, and `SHA256SUMS.txt` are published for `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`:

- **GitHub Releases:** [github.com/jpetrucciani/back9/releases](https://github.com/jpetrucciani/back9/releases)
- **Static binary mirror:** `https://static.g7c.us/back9/<version>/bin/<system>/<bin>` (with `/back9/latest` pointing to the current release)
- **Container image (`FROM scratch`, `linux/amd64` + `linux/arm64`):** `ghcr.io/jpetrucciani/back9-stub:v<version>` (used by `wedge` and `hook k8s://` EphemeralContainers)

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

The pinned [default.nix](../default.nix) exposes a reproducible `pkg` derivation (~6.6 MiB single-path closure on Linux) that runs `tektite test .`, builds all four binaries (100% static musl ELFs on Linux; native Mach-O on `aarch64-darwin`), and runs install checks:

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
export PATH="$PWD/target/release:$PATH"
```

Verify static linkage on Linux:

```bash
file target/release/fore target/release/wedge target/release/hook target/release/back9-stub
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

Release archives on GitHub Releases bundle pre-generated completions and manpages for all four binaries under `share/`.
