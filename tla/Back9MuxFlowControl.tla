---- MODULE Back9MuxFlowControl ----
\* TLA+ formal specification of `back9-mux` credit-based flow control and
\* Stream 0 priority bypass (`crates/back9-mux/src/lib.tek` backed by Tektite's
\* `std::mux` runtime).
\*
\* Code mapping:
\*   - SendData          -> back9_send_framed_u32 / mux_send_bytes (credit check + closed guard)
\*   - RecvAndReplenish  -> mux_recv_bytes + mux_replenish (capped at MaxWindow)
\*   - SendControl       -> mux_send_control (Stream 0 bypasses data-stream credit)
\*   - DeliverControl    -> mux_poll_control (drains prioritized Stream 0 control frames)
\*   - CloseStream       -> mux stream teardown (drains inflight & blocks future sends)
\*
\* Verify with everystate (`./scripts/verify-tla.sh`):
\*   everystate -workers auto -config tla/Back9MuxFlowControl.cfg tla/Back9MuxFlowControl.tla
\*   everystate -config tla/Back9MuxFlowControlBrokenOverflow.cfg tla/Back9MuxFlowControl.tla (expect exit 12)
\*   everystate -config tla/Back9MuxFlowControlBrokenControlStarvation.cfg tla/Back9MuxFlowControl.tla (expect exit 12)

EXTENDS Integers

CONSTANTS
    Streams,
    MaxWindow,
    EnforceCreditLimit,
    ControlBypassEnabled

VARIABLES
    credit,
    inflight,
    closed,
    controlPending,
    controlBlocked

vars == <<credit, inflight, closed, controlPending, controlBlocked>>

Init ==
    /\ credit = [s \in Streams |-> MaxWindow]
    /\ inflight = [s \in Streams |-> 0]
    /\ closed = [s \in Streams |-> FALSE]
    /\ controlPending = 0
    /\ controlBlocked = FALSE

SendData(s) ==
    /\ ~closed[s]
    /\ IF EnforceCreditLimit THEN credit[s] > 0 ELSE TRUE
    /\ credit' = [credit EXCEPT ![s] = credit[s] - 1]
    /\ inflight' = [inflight EXCEPT ![s] = inflight[s] + 1]
    /\ UNCHANGED <<closed, controlPending, controlBlocked>>

RecvAndReplenish(s) ==
    /\ ~closed[s]
    /\ inflight[s] > 0
    /\ inflight' = [inflight EXCEPT ![s] = inflight[s] - 1]
    /\ credit' = [credit EXCEPT ![s] = IF credit[s] + 1 > MaxWindow THEN MaxWindow ELSE credit[s] + 1]
    /\ UNCHANGED <<closed, controlPending, controlBlocked>>

SendControl ==
    /\ controlPending < 2
    /\ IF ControlBypassEnabled
       THEN /\ controlPending' = controlPending + 1
            /\ controlBlocked' = FALSE
       ELSE IF \E s \in Streams: credit[s] = 0
            THEN /\ controlBlocked' = TRUE
                 /\ UNCHANGED controlPending
            ELSE /\ controlPending' = controlPending + 1
                 /\ UNCHANGED controlBlocked
    /\ UNCHANGED <<credit, inflight, closed>>

DeliverControl ==
    /\ controlPending > 0
    /\ controlPending' = controlPending - 1
    /\ UNCHANGED <<credit, inflight, closed, controlBlocked>>

CloseStream(s) ==
    /\ ~closed[s]
    /\ closed' = [closed EXCEPT ![s] = TRUE]
    /\ inflight' = [inflight EXCEPT ![s] = 0]
    /\ UNCHANGED <<credit, controlPending, controlBlocked>>

Next ==
    \/ \E s \in Streams: SendData(s)
    \/ \E s \in Streams: RecvAndReplenish(s)
    \/ \E s \in Streams: CloseStream(s)
    \/ SendControl
    \/ DeliverControl

Spec == Init /\ [][Next]_vars

\* Safety Invariant 1: Per-stream credit never goes negative or exceeds MaxWindow.
CreditBounds ==
    \A s \in Streams: credit[s] >= 0 /\ credit[s] <= MaxWindow

\* Safety Invariant 2: Total buffered frames per stream never exceed MaxWindow.
BoundedInflight ==
    \A s \in Streams: inflight[s] >= 0 /\ inflight[s] <= MaxWindow

\* Safety Invariant 3: Closed streams never hold phantom inflight data.
ClosedMeansEmpty ==
    \A s \in Streams: closed[s] => inflight[s] = 0

\* Safety Invariant 4: Stream 0 control/signals are never starved by saturated data streams.
ControlNeverStarved ==
    ~controlBlocked

====
