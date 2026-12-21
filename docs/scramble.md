# `scramble` — Selector-Wide Multi-Pod & Multi-Container Fan-Out

`scramble` fans out `ps`, color-tagged `logs` (with `-f` live follow and new-pod discovery), and `exec` across every Kubernetes pod matching a label selector — or across matching Docker/Podman containers — with zero `kubectl` and zero `stern` required.

::: tip Pure-`.tek` direct mTLS Kubernetes fan-out + Docker/Podman support
`scramble` uses `back9-net`'s built-in HTTPS/mTLS client and RFC 6455 WebSocket (`v4.channel.k8s.io`) `/exec` client directly against `$KUBECONFIG` (with `--kubectl` fallback for OIDC exec-plugin kubeconfigs, `--api-url` for `kubectl proxy`, and `docker://` / `podman://` for container fan-out).
:::

## Usage

```bash
scramble <ps|logs|exec> [OPTIONS] [TARGET] [-- <COMMAND>...]
```

- **Kubernetes selector:** `k8s://<ns>/<label-selector>` (e.g. `k8s://prod/app=api,tier=web`), `k8s://<ns>` (all pods in `<ns>`), or `-n <ns> -l <selector>`
- **Docker / Podman containers:** `docker://[name-or-label-filter]` or `podman://[name-or-label-filter]`

## Options

| Flag                  | Short | Env               | Default                     | Description                                                                   |
| --------------------- | ----- | ----------------- | --------------------------- | ----------------------------------------------------------------------------- |
| `--namespace <ns>`    | `-n`  | `BACK9_NAMESPACE` | `default`                   | Kubernetes namespace (overrides `k8s://<ns>/...`)                             |
| `--selector <expr>`   | `-l`  | —                 | `""`                        | Label selector (`app=api,env=prod`) or Docker name/label filter               |
| `--container <name>`  | `-c`  | —                 | auto-detected               | Container name inside each pod (auto-detected from pod spec if empty)         |
| `--tail <lines>`      | `-T`  | —                 | `50`                        | Number of historical log lines per pod for `logs`                             |
| `--since <seconds>`   | `-S`  | —                 | `0`                         | Only return logs newer than this many seconds                                 |
| `--follow`            | `-f`  | —                 | `false`                     | Continuously follow logs across matching pods (discovers newly started pods)  |
| `--no-color`          | `-C`  | —                 | `false`                     | Disable ANSI color prefixes on `[pod]` tags                                   |
| `--kubeconfig <path>` | `-k`  | —                 | `$KUBECONFIG` / `~/.kube/…` | Path to kubeconfig file                                                       |
| `--api-url <url>`     | `-u`  | —                 | `""`                        | Direct Kubernetes API URL (e.g. `http://127.0.0.1:8001` from `kubectl proxy`) |
| `--kubectl`           | `-K`  | —                 | `false`                     | Use `kubectl exec` instead of direct TLS WebSocket for `exec`                 |
| `<action>`            | —     | —                 | _(required)_                | `ps`, `logs`, or `exec`                                                       |
| `<target>`            | —     | —                 | `""`                        | `k8s://<ns>[/<selector>]`, `docker://[filter]`, or `podman://[filter]`        |
| `-- <cmd...>`         | —     | —                 | —                           | Command to execute on every matching pod/container (for `exec`)               |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

### Fast Pod Inventory (`ps`)

```bash
scramble ps k8s://prod/app=api
scramble ps k8s://prod
scramble ps docker://web
```

### Color-Tagged Multi-Pod Log Tailing (`logs`, Replaces `stern`)

```bash
# Tail last 100 lines across every replica matching app=api and follow new lines:
scramble logs k8s://prod/app=api --tail 100 -f

# Follow logs across a Docker Compose project prefix:
scramble logs docker://myapp --tail 50
```

### Fan-Out Command Execution (`exec`)

```bash
# Check kernel load average or disk usage across every replica:
scramble exec k8s://prod/app=api -- cat /proc/loadavg

# Run a command across all matching local Docker/Podman containers:
scramble exec docker://worker -- sh -c 'hostname && uptime'
```
