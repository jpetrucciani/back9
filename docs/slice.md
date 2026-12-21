# `slice` — Intercept or Mirror Inbound Traffic to `localhost`

`slice` is the exact mirror of [`hook`](/hook): instead of tunneling outbound packets from your laptop to a remote network, `slice` listens inside a running **Kubernetes pod**, **Docker or Podman container**, or **SSH host** and forwards — or mirrors — inbound TCP/HTTP connections straight to `localhost:<local_port>` on your workstation over `back9-mux`.

::: tip Zero cluster-side daemon, zero CRDs, zero `CAP_NET_ADMIN`
Paired with [`hook`](/hook) (outbound `/net` + CoreDNS), `slice` replaces heavy Telepresence / mirrord installations with two tiny static binaries: full TCP intercept, HTTP `--header` personal intercepts (routing only your requests to your laptop while all other traffic flows untouched to `--fallback`), and `--mirror` shadow traffic.
:::

## How It Works

```text
  Cluster / Remote Caller                 K8s Pod / Docker / SSH (back9-stub)          Local Laptop (slice)
  ┌─────────────────────┐                ┌───────────────────────────────────┐        ┌──────────────────────┐
  │ HTTP / gRPC / TCP   │───► :8080 ────►│ back9-stub --mode slice --stdio   │        │                      │
  │  (X-Dev: jacobi)    │                │   • match --header? ──► mux (TCP) │───────►│  127.0.0.1:3000      │
  │  (other traffic)    │                │   • else ──► --fallback :8081     │        │  (your local server) │
  └─────────────────────┘                │   • --mirror? send to BOTH!       │        └──────────────────────┘
                                         └───────────────────────────────────┘
```

1. **Full TCP intercept (default):** Every inbound connection hitting `<remote_port>` on the target pod/container/host is multiplexed over `back9-mux` (`kind=4`, one `stream_id` per concurrent TCP flow) straight to `127.0.0.1:<local_port>` — works for HTTP, gRPC, WebSockets, Postgres, Redis, or any raw TCP protocol.
2. **HTTP header-filtered personal intercept (`--header` + `--fallback`):** `back9-stub` inspects the incoming HTTP headers on each connection. Requests matching `--header "X-Dev: jacobi"` (case-insensitive header name; supports `Key: Value` or `Key=Value`) are routed to your laptop, while every other request is proxied directly to `--fallback <host:port>` on the remote side with zero impact on teammates.
3. **Shadow traffic mirroring (`--mirror` + `--fallback`):** Live traffic is proxied to `--fallback <host:port>` (which serves the authoritative response back to the caller) while a live copy of every request is streamed simultaneously to your local `127.0.0.1:<local_port>` so you can test local builds against real traffic without risking production responses.

## Usage

```bash
slice [OPTIONS] [TARGET] <REMOTE_PORT>:<LOCAL_PORT>
```

- **Port mapping:** `<remote_port>:<local_port>`, `<bind_ip>:<remote_port>:<local_port>`, or `<port>` (same port both sides). Also accepted via `-p`/`--ports`.
- **Targets:** `k8s://<ns>/<pod>`, `docker://<container>`, `podman://<container>`, `[ssh://]<user@host>`, or local `--stub`.

## Options

| Flag                     | Short | Env               | Default                                  | Description                                                                       |
| ------------------------ | ----- | ----------------- | ---------------------------------------- | --------------------------------------------------------------------------------- |
| `--ports <spec>`         | `-p`  | —                 | positional `mapping`                     | Port mapping `<remote_port>:<local_port>` or `<bind>:<remote_port>:<local_port>`  |
| `--local-host <host>`    | `-H`  | —                 | `127.0.0.1`                              | Local destination host for intercepted traffic                                    |
| `--fallback <host:port>` | `-f`  | —                 | `""`                                     | Remote fallback upstream for non-matching `--header` or authoritative `--mirror`  |
| `--header <K:V>`         | `-M`  | —                 | `""`                                     | Intercept only HTTP requests matching `Header: Value` (others go to `--fallback`) |
| `--mirror`               | `-m`  | —                 | `false`                                  | Mirror live traffic to localhost while `--fallback` serves the real response      |
| `--stub <path>`          | `-S`  | `BACK9_STUB`      | `""`                                     | Path to local `back9-stub` binary for live two-process mode                       |
| `--remote-stub <path>`   | `-R`  | —                 | `""`                                     | Path to `back9-stub` on remote SSH target (auto-bootstrapped if empty)            |
| `--push-stub <path>`     | `-P`  | —                 | `""`                                     | Upload/inject a local Linux `back9-stub` over SSH or `docker`/`podman cp`         |
| `--arch <system>`        | `-a`  | —                 | auto-detected                            | Target Linux arch (`x86_64-linux` or `aarch64-linux`)                             |
| `--container <name>`     | `-c`  | `BACK9_CONTAINER` | auto-detected                            | Target Kubernetes container name (auto-detected from pod spec if empty)           |
| `--image <ref>`          | `-i`  | —                 | `ghcr.io/jpetrucciani/back9-stub:v0.2.1` | Sidecar / EphemeralContainer image containing `/back9-stub`                       |
| `--ephemeral <name>`     | `-e`  | —                 | `""`                                     | Attach to an already-running ephemeral container name                             |
| `--kubeconfig <path>`    | `-k`  | —                 | `$KUBECONFIG` / `~/.kube/config`         | Path to kubeconfig file                                                           |
| `--kubectl`              | `-K`  | —                 | `false`                                  | Use `kubectl exec -i` transport instead of direct TLS WebSocket                   |
| `--sidecar`              | `-D`  | —                 | `false`                                  | Force sidecar container (`docker/podman run --network=container:...`)             |
| `<target>`               | —     | —                 | `""`                                     | `k8s://<ns>/<pod>`, `docker://<c>`, `podman://<c>`, or `[ssh://]user@host`        |
| `<mapping>`              | —     | —                 | `""`                                     | Port mapping `<remote_port>:<local_port>` (alternative to `--ports`)              |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Personal Header Intercept on a Staging Kubernetes Pod

Run your service locally on `:3000`, pair `hook` (so your local server can reach internal cluster DBs/services) with `slice` (so staging requests carrying `X-Dev: jacobi` hit your laptop):

```bash
# Terminal 1 — run your local app inside the cluster's outbound network:
hook k8s://staging/api-0 -- cargo run

# Terminal 2 — route X-Dev: jacobi traffic to localhost:3000, everything else to the real pod on :8080:
slice k8s://staging/api-0 9080:3000 --header "X-Dev: jacobi" --fallback 127.0.0.1:8080
```

### Mirror Live Traffic Against a Local Build

```bash
slice k8s://prod/api-0 9080:3000 --mirror --fallback 127.0.0.1:8080
```

### Intercept Traffic From a Docker Container or SSH Bastion

```bash
slice docker://my-gateway 9080:3000
slice user@staging-bastion 8443:3000
```

### Local Two-Process Verification (`--stub`)

```bash
# Start a tiny local HTTP server on :13000, then expose it on :18080 through back9-stub:
python3 -m http.server 13000 &
slice --stub "$(command -v back9-stub)" 18080:13000 &
curl -fsS http://127.0.0.1:18080/
```
