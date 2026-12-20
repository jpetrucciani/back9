# Architecture

`back9` is organized as a single Tektite workspace ([tektite.toml](../tektite.toml)) with three shared internal library crates and four thin binary entrypoints.

## Wire & Transport Overview

```text
  Local side (fore / wedge / hook)                 Remote side (back9-stub)
  ┌──────────────────────────────┐                 ┌──────────────────────────────┐
  │ 9P2000.L LocalFS / NixStore  │──┐           ┌──│ Tier 1 (v9fs) / Tier 2 (FUSE)│
  │ PTY / Stdio / Signals        │──┤ back9-mux ├──│   or Tier 3 Materialization  │
  │ L3 IPv4/TCP/UDP (tun0)       │──┘  (wire)   └──│ Userspace TCP/UDP Egress     │
  └──────────────────────────────┘                 └──────────────────────────────┘
                 │                                                ▲
                 └──── Stream 0 (Control: Resize/Signal/Exit) ────┘
                       bypasses saturated data-stream credits
```

## Workspace Crates

| Crate           | Path                                                              | Responsibility                                                                                                                                                             |
| --------------- | ----------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **`back9-mux`** | [`crates/back9-mux/src/lib.tek`](../crates/back9-mux/src/lib.tek) | Credit-based binary stream multiplexer (`NineP` = 1, `Stdio` = 2, `NetL3` = 3) with prioritized Stream 0 control channel (`MuxEvent::Resize`, `Signal`, `Exit`, `Closed`). |
| **`back9-9p`**  | [`crates/back9-9p/src/lib.tek`](../crates/back9-9p/src/lib.tek)   | `9P2000.L` (`v9fs`) server providers for `fore` (confined `LocalFS`) and `wedge` (read-only Nix closure filter), plus canonical `v9fs` mount command formatting.           |
| **`back9-net`** | [`crates/back9-net/src/lib.tek`](../crates/back9-net/src/lib.tek) | Verified IPv4/UDP L3 packet construction, RFC 6455 WebSocket text framing, and Kubernetes `EphemeralContainers` JSON patch builder.                                        |

## Binaries

| Binary           | Entrypoint                                      | Crates Used                          | Static Linux Size |
| ---------------- | ----------------------------------------------- | ------------------------------------ | ----------------: |
| **`fore`**       | [`bins/fore.tek`](../bins/fore.tek)             | `back9-mux`, `back9-9p`              |          ~821 KiB |
| **`wedge`**      | [`bins/wedge.tek`](../bins/wedge.tek)           | `back9-mux`, `back9-9p`, `back9-net` |          ~813 KiB |
| **`hook`**       | [`bins/hook.tek`](../bins/hook.tek)             | `back9-mux`, `back9-net`             |          ~781 KiB |
| **`back9-stub`** | [`bins/back9_stub.tek`](../bins/back9_stub.tek) | `back9-mux`, `back9-9p`, `back9-net` |          ~709 KiB |

## Flow-Control Design

All transports (local loopback TCP, two-process `stdio`, `ssh -T`, or Kubernetes WebSocket `/exec`) share one multiplexed wire protocol:

- **Stream 0 (Control):** Always bypasses data-stream flow-control credit windows so `SIGWINCH` resizes, `SIGINT`/`SIGTERM` forwarding, and exit notifications can never be starved by a saturated `9P2000.L` or `NetL3` transfer.
- **Streams 1..N (Data):** Each stream maintains a bounded credit window (`0 <= credit[s] <= MaxWindow` and `0 <= inflight[s] <= MaxWindow`). On stream close, inflight frames are drained and subsequent sends are rejected.

The flow-control state machine is formally verified with TLA+ and `everystate` — see [Formal Verification (TLA+)](/VERIFICATION).

## Capability Discipline

`tektite.toml` declares `capabilities = ["sys_raw"]` only because `back9` invokes low-level OS primitives (PTY/subprocess execution, mount-tier probing, Nix closure resolution, and `resolv.conf` generation). Every low-level call is isolated inside an explicit `trusted { ... }` block and audited in CI via `tektite lint --json`.
