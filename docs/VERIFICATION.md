# Formal Verification (TLA+)

`back9` formally verifies the credit-based flow-control and Stream 0 priority bypass protocol of `back9-mux` using [TLA+](https://lamport.azurewebsites.net/tla/tla.html) and [everystate](https://github.com/jpetrucciani/everystate).

## Audited State Machine Ledger

| Spec                                                            | Code Mapping                                                                           | Bounds                              | Distinct States     | Max Depth | Status          |
| --------------------------------------------------------------- | -------------------------------------------------------------------------------------- | ----------------------------------- | ------------------- | --------- | --------------- |
| [`tla/Back9MuxFlowControl.tla`](../tla/Back9MuxFlowControl.tla) | [`crates/back9-mux/src/lib.tek`](../crates/back9-mux/src/lib.tek) + Tektite `std::mux` | `Streams = {1, 2}`, `MaxWindow = 2` | 108 (397 generated) | 9         | Pass (exit `0`) |

## Action-to-Code Mapping

| TLA+ Action           | Code Behavior                                                                                                                                                       |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SendData(s)`         | `back9_send_framed_u32` / `mux_send_bytes`: rejects sends on closed streams and enforces `credit[s] > 0` before decrementing credit and incrementing `inflight[s]`. |
| `RecvAndReplenish(s)` | `mux_recv_bytes` + `mux_replenish`: drains one inflight frame and replenishes credit capped at `MaxWindow`.                                                         |
| `SendControl`         | `mux_send_control`: enqueues Stream 0 control frames (`Resize`, `Signal`, `Exit`), bypassing saturated data-stream credits when `ControlBypassEnabled = TRUE`.      |
| `DeliverControl`      | `mux_poll_control`: drains pending prioritized Stream 0 control frames.                                                                                             |
| `CloseStream(s)`      | Stream teardown: marks `closed[s] = TRUE`, drains `inflight[s]` to `0`, and blocks further data sends.                                                              |

## Safety Invariants Checked

1. **`CreditBounds`**: `\A s \in Streams: credit[s] >= 0 /\ credit[s] <= MaxWindow`
2. **`BoundedInflight`**: `\A s \in Streams: inflight[s] >= 0 /\ inflight[s] <= MaxWindow`
3. **`ClosedMeansEmpty`**: `\A s \in Streams: closed[s] => inflight[s] = 0`
4. **`ControlNeverStarved`**: `~controlBlocked`

## Mutation-Kill Coverage

Each safety mechanism has a dedicated broken configuration that must fail with exit code `12` (invariant violation):

| Config                                                                                                        | Mutation                       | Violated Invariant                                                   | Counterexample Depth | Expected Exit |
| ------------------------------------------------------------------------------------------------------------- | ------------------------------ | -------------------------------------------------------------------- | -------------------- | ------------- |
| [`tla/Back9MuxFlowControlBrokenOverflow.cfg`](../tla/Back9MuxFlowControlBrokenOverflow.cfg)                   | `EnforceCreditLimit = FALSE`   | `CreditBounds` (`credit = <<-1, 2>>`, `inflight = <<3, 0>>`)         | 4                    | `12`          |
| [`tla/Back9MuxFlowControlBrokenControlStarvation.cfg`](../tla/Back9MuxFlowControlBrokenControlStarvation.cfg) | `ControlBypassEnabled = FALSE` | `ControlNeverStarved` (`controlBlocked = TRUE` when `credit[1] = 0`) | 4                    | `12`          |

## Re-Running Locally

Run the single verification script used both locally and in [ci.yml](../.github/workflows/ci.yml):

```bash
./scripts/verify-tla.sh
```

If `everystate` is installed (included in [default.nix](../default.nix)), the script runs it directly; otherwise it falls back to `npx --yes everystate`.
