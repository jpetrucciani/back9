# `fairway` — Literal Plan 9 `/k8s` FUSE Filesystem

`fairway` mounts a Kubernetes cluster or namespace as a local, read-only, rootless FUSE directory tree — turning pods, logs, services, ConfigMaps, and base64-decoded Secrets into ordinary files you can inspect with `ls`, `cat`, `rg`, `jq`, or `$EDITOR`, with zero `kubectl` dependency.

::: tip Rootless Linux FUSE + Zero-FUSE `--snapshot` (macOS & Linux)
`fairway` talks directly to your Kubernetes API server over `back9-net`'s built-in HTTPS/mTLS client (`$KUBECONFIG`, `~/.kube/config`, or `--api-url` for `kubectl proxy`), lazily caching API responses and exposing them inside an unprivileged `CLONE_NEWUSER|CLONE_NEWNS` + `/dev/fuse` mount (zero root, zero `fusermount3`). On macOS or FUSE-less sandboxes, pass `--snapshot <dir>` to materialize the tree to disk cleanly.
:::

## Virtual Tree Layout

```text
<mount>/
├── cluster-info.txt
└── namespaces/
    └── <ns>/
        ├── pods/
        │   └── <pod>/
        │       ├── status.txt      # name, phase, podIP, nodeName, container
        │       ├── logs            # live pod logs (--tail lines)
        │       └── raw.json        # raw Pod JSON
        ├── services/
        │   └── <svc>/
        │       ├── summary.txt     # name, type, clusterIP
        │       └── raw.json        # raw Service JSON
        ├── configmaps/
        │   └── <cm>/
        │       ├── raw.json
        │       └── <data-key>      # each ConfigMap key as a readable file
        └── secrets/                # omitted when --no-secrets is passed
            └── <sec>/
                ├── raw.json
                └── <data-key>      # automatically base64-decoded!
```

## Usage

```bash
fairway [OPTIONS] [-- <COMMAND>...]
```

## Options

| Flag                  | Short | Env               | Default                     | Description                                                                   |
| --------------------- | ----- | ----------------- | --------------------------- | ----------------------------------------------------------------------------- |
| `--namespace <ns>`    | `-n`  | `BACK9_NAMESPACE` | `""` (all namespaces)       | Restrict mount to a single namespace                                          |
| `--mount <dir>`       | `-m`  | —                 | `/tmp/back9-fairway-<pid>`  | Local mountpoint directory                                                    |
| `--snapshot <dir>`    | `-o`  | —                 | `""`                        | Export the virtual `/k8s` tree to a local directory without FUSE              |
| `--tail <lines>`      | `-l`  | —                 | `200`                       | Number of log lines exposed per pod `logs` file                               |
| `--no-secrets`        | `-X`  | —                 | `false`                     | Omit `secrets/` from the mounted namespace tree                               |
| `--kubeconfig <path>` | `-k`  | —                 | `$KUBECONFIG` / `~/.kube/…` | Path to kubeconfig file                                                       |
| `--api-url <url>`     | `-u`  | —                 | `""`                        | Direct Kubernetes API URL (e.g. `http://127.0.0.1:8001` from `kubectl proxy`) |
| `--tty`               | `-t`  | —                 | `false`                     | Allocate an interactive PTY for the local command                             |
| `-- <cmd...>`         | —     | —                 | `$SHELL` / `/bin/sh`        | Local command to run inside the mounted `/k8s` tree                           |

Shared flags (`-h`/`--help`, `-V`/`--version`, `--completions <shell>`, `--manpage`, `--mcp-serve`) are available on every `back9` binary.

## Examples

```bash
# Drop into your local shell inside a live Kubernetes namespace tree:
fairway -n prod

# Search across every pod's logs in a namespace using ripgrep:
fairway -n prod -- sh -c 'rg "ERROR|panic" namespaces/prod/pods/*/logs'

# Inspect a ConfigMap key or base64-decoded Secret value with plain cat:
fairway -n prod -- cat namespaces/prod/configmaps/api-config/config.yaml
fairway -n prod -- cat namespaces/prod/secrets/db-creds/dsn

# Export a namespace snapshot without FUSE (works on macOS too):
fairway -n prod --no-secrets --snapshot ./prod-snapshot
```
