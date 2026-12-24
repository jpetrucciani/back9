# `hook` — Borrow Remote `/net` for One Command

`hook` tunnels Layer-3 IPv4/UDP and IPv4/TCP traffic across a `back9-mux` `NetL3` stream (channel kind `3`), verifies RFC 1071 IPv4 header checksums, runs userspace TCP/UDP egress forwarding without requiring `CAP_NET_ADMIN` on the remote side, and generates an isolated `resolv.conf`.

::: tip End-to-end `hook` is live
`hook <target> -- <cmd...>` (SSH or `k8s://<ns>/<pod>`) and local two-process mode (`hook --stub <path> -- <cmd...>`) both run the full pure-`.tek` stack: an unprivileged local `CLONE_NEWUSER|CLONE_NEWNET|CLONE_NEWNS` sandbox with `tun0` (`10.200.0.2/24`, default route via `10.200.0.1`), a private bind-mounted `/etc/resolv.conf`, and raw IPv4/UDP/TCP/DNS packet tunneling over `back9-mux` Stream 3 to zero-`CAP_NET_ADMIN` userspace egress on `back9-stub`.
:::

::: info Platform note
Live `tun0` network-namespace isolation (`CLONE_NEWUSER|CLONE_NEWNET` + `/dev/net/tun`) is **Linux-only** on the local side (`fore`, `wedge`, `slice`, `scramble`, `chip --pull`, and `fairway --snapshot` work from both macOS and Linux). On `aarch64-darwin`, `hook` builds cleanly and supports `--local` L3/egress verification mode.
:::

## How It Works

When a local tool (`psql`, `curl`, `grpcurl`, a test runner) needs to reach an internal ClusterIP, CoreDNS name, or private VPC host, system-wide VPNs and `kubectl port-forward` chains quickly get in the way. `hook` borrows the remote network namespace for **one command only**, leaving the rest of your machine untouched.

```text
  Local netns (hook)                              Remote host/pod (back9-stub)
  ┌─────────────────────────────┐                 ┌──────────────────────────────┐
  │ CLONE_NEWUSER|CLONE_NEWNET  │                 │ Zero-CAP_NET_ADMIN userspace │
  │ Private resolv.conf (--dns) │                 │   IPv4/TCP & IPv4/UDP egress │
  │ tun0 L3 packets (RFC 1071)  │◄─── NetL3 ─────►│   -> CoreDNS / ClusterIP /   │
  │ Single local <cmd...>       │   back9-mux     │      private VPC services    │
  └─────────────────────────────┘                 └──────────────────────────────┘
```

1. **Isolate one command in a local network namespace:** `hook` probes unprivileged user namespaces (`CLONE_NEWUSER|CLONE_NEWNET`) and `/dev/net/tun`, and writes a scoped `resolv.conf` pointing at `--dns` (via `--resolv-dir`) so DNS queries from the hooked command resolve against the remote environment without modifying `/etc/resolv.conf`.
2. **Frame raw L3 IPv4 packets over `back9-mux`:** Packets are verified with RFC 1071 IPv4 header checksums (`back9-net`) and shipped over `back9-mux` channel kind `3` (`NetL3`) alongside prioritized Stream 0 control frames.
3. **Forward TCP & UDP in userspace with zero remote privileges:** On the remote end, `back9-stub` terminates the IPv4/TCP and IPv4/UDP flows using ordinary unprivileged sockets — no `CAP_NET_ADMIN`, no remote `tun` device, and no `iptables` rules required inside a pod or SSH host.
4. **Clean teardown on exit:** When `<cmd...>` exits, the local namespace and tunnel disappear automatically.

## Usage

```bash
hook [OPTIONS] [TARGET] [-- <COMMAND>...]
```

## Options

| Flag                   | Short | Env          | Default                                  | Description                                                                    |
| ---------------------- | ----- | ------------ | ---------------------------------------- | ------------------------------------------------------------------------------ |
| `--dns <ip>`           | `-d`  | `BACK9_DNS`  | `10.200.0.1`                             | Isolated nameserver IP for `tun0` `resolv.conf`                                |
| `--query <name>`       | `-q`  | —            | `A:postgres.prod.svc.cluster.local`      | Probe DNS/service query for `--local` L3 verification                          |
| `--resolv-dir <dir>`   | `-r`  | —            | `""`                                     | Directory to write isolated `resolv.conf`                                      |
| `--stub <path>`        | `-s`  | `BACK9_STUB` | `""`                                     | Path to local `back9-stub` binary for live two-process `tun0` + `NetL3` egress |
| `--remote-stub <path>` | `-R`  | —            | `""`                                     | Path to `back9-stub` on remote SSH target (auto-bootstrapped if omitted)       |
| `--push-stub <path>`   | `-P`  | —            | `""`                                     | Upload a local Linux `back9-stub` over SSH stdin (air-gapped/dev hosts)        |
| `--container <name>`   | `-c`  | —            | auto-detected                            | Target Kubernetes container name for `k8s://` targets (auto-detected if empty) |
| `--image <ref>`        | `-i`  | —            | `ghcr.io/jpetrucciani/back9-stub:v0.2.4` | EphemeralContainer image containing `/back9-stub` for `k8s://` targets         |
| `--ephemeral <name>`   | `-e`  | —            | `""`                                     | Attach to an already-running ephemeral container name                          |
| `--kubeconfig <path>`  | `-k`  | —            | `$KUBECONFIG` / `~/.kube/config`         | Path to kubeconfig file for `k8s://` targets                                   |
| `--local`              | `-l`  | —            | `false`                                  | Run in local loopback L3 verification mode                                     |
| `<target>`             | —     | —            | `""`                                     | Remote target (`ssh://<host>`, `user@host`, or `k8s://<ns>/<pod>`)             |
| `-- <cmd...>`          | —     | —            | —                                        | Local command to execute inside borrowed `/net`                                |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Borrow a Remote SSH Host or Kubernetes Pod's `/net`

```bash
# Borrow a bastion/VPC host's network + DNS for one command:
hook user@vpc-bastion -- curl -fsS http://internal.service.local/healthz

# Borrow a Kubernetes pod's CoreDNS + ClusterIP network for one command:
hook k8s://prod/web-0 -- psql postgres://postgres.prod.svc.cluster.local/app

# Local two-process tun0 + userspace egress test:
hook --stub "$(command -v back9-stub)" -- cat /etc/resolv.conf
```

### Local Loopback Verification Mode

```bash
hook --local \
  --dns 10.200.0.1 \
  --query postgres.prod.svc.cluster.local \
  --resolv-dir /tmp/hook-resolv \
  -- echo "inside hooked netns"

cat /tmp/hook-resolv/resolv.conf
rm -rf /tmp/hook-resolv
```

This verifies:

- User-namespace (`CLONE_NEWUSER`) and `/dev/net/tun` capability probing
- Live `back9-mux` `NetL3` TCP framing with RFC 1071 IPv4 checksum validation
- Userspace IPv4/UDP and IPv4/TCP egress roundtrips (zero `CAP_NET_ADMIN`)
- Isolated `resolv.conf` generation
