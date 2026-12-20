# `wedge` — Hot-Inject `/nix/store` Into Pods

`wedge` exposes a filtered, read-only subset of `/nix/store` over `9P2000.L`, builds a Kubernetes `EphemeralContainers` strategic-merge patch and RFC 6455 WebSocket exec frame, and optionally materializes a Nix closure into a writable directory (Tier-3 zero-privilege mode for `FROM scratch` / distroless containers).

::: info `v0.1.0` status
`--local` verification mode (closure computation via `sys_nix_closure`, read-only `9P2000.L` closure filtering, Tier-3 `--materialize`, Kubernetes `EphemeralContainers` patch construction, and WebSocket framing) is live today. `<pod>` is parsed for CLI stability while live Kubernetes API submission is wired up.
:::

## How It Works

Production containers built `FROM scratch` or distroless deliberately omit shells, `strace`, `tcpdump`, and `gdb`. Rebuilding and redeploying an image with debug tools destroys the live failure state. `wedge` borrows tools straight from your local `/nix/store` into the running pod — without exposing the rest of your store.

```text
  Local machine (wedge)                           Running K8s Pod (back9-stub)
  ┌─────────────────────────────┐                 ┌──────────────────────────────┐
  │ /nix/store (filtered to     │                 │ EphemeralContainer attached  │
  │   requested closure ONLY)   │◄─── NineP ──────┤  to target container's PIDns │
  │ $KUBECONFIG + K8s patch     │──── WS /exec ──►│ Tier 1/2 mount or Tier 3     │
  │   (EphemeralContainers)     │   back9-mux     │   zero-priv materialization  │
  └─────────────────────────────┘                 └──────────────────────────────┘
```

1. **Compute the exact transitive closure:** Given a store path or closure CSV (`--closure`), `sys_nix_closure` resolves the minimal dependency set (via `nix-store -qR` when available).
2. **Filter `/nix/store` at the `9P2000.L` boundary:** `back9-9p` starts a read-only `NixStore` provider that only serves paths in the allowed closure. Any lookup for sibling store entries returns `ENOENT`, keeping unrelated local derivations invisible to the cluster.
3. **Attach over Kubernetes `EphemeralContainers` + WebSocket `/exec`:** `back9-net` builds the strategic-merge `ephemeralContainers` patch targeting `--container` and wraps session traffic in RFC 6455 WebSocket frames over the standard Kubernetes API server (reusing your `$KUBECONFIG`, no cluster ingress or sidecar ports).
4. **Adapt to container privileges automatically:** Inside the pod, `back9-stub` negotiates the highest mount tier allowed by the pod's security context — kernel `v9fs` (Tier 1), `/dev/fuse` (Tier 2), or zero-privilege closure materialization into writable storage (Tier 3, `--materialize`), which works even in locked-down `FROM scratch` pods.

## Usage

```bash
wedge [OPTIONS] [POD] [-- <COMMAND>...]
```

## Options

| Flag                  | Short | Env               | Default | Description                                 |
| --------------------- | ----- | ----------------- | ------- | ------------------------------------------- |
| `--store <dir>`       | `-s`  | `BACK9_STORE`     | `""`    | Local Nix store root directory              |
| `--closure <spec>`    | `-C`  | —                 | `""`    | Closure CSV or store path to expose         |
| `--materialize <dir>` | `-M`  | —                 | `""`    | Tier-3 zero-privilege destination directory |
| `--container <name>`  | `-c`  | `BACK9_CONTAINER` | `app`   | Target Kubernetes container name            |
| `--local`             | `-l`  | —                 | `false` | Run in local verification mode              |
| `<pod>`               | —     | —                 | `""`    | Target Kubernetes `<ns>/<pod>`              |
| `-- <cmd...>`         | —     | —                 | —       | Command to execute after `--`               |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Local Closure Filtering & Tier-3 Materialization

Verifies that only requested store paths are exposed and copied, while sibling store entries stay invisible:

```bash
mkdir -p /tmp/fake-store/aaa-strace/bin /tmp/fake-store/zzz-secret/bin
echo "strace-bin" > /tmp/fake-store/aaa-strace/bin/strace
echo "secret"     > /tmp/fake-store/zzz-secret/bin/secret

wedge --local \
  --store /tmp/fake-store \
  --closure aaa-strace \
  --materialize /tmp/injected-store \
  --container distroless-app

ls /tmp/injected-store
# aaa-strace (never zzz-secret)
rm -rf /tmp/fake-store /tmp/injected-store
```

### Real Nix Store Path

When `nix-store` is available, `sys_nix_closure` computes the transitive closure automatically:

```bash
wedge --local --store /nix/store --closure "$(which strace)" --container app
```
