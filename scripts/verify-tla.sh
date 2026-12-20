#!/usr/bin/env bash
set -euo pipefail

EVERYSTATE="${EVERYSTATE:-everystate}"
if ! command -v "${EVERYSTATE}" >/dev/null 2>&1; then
  EVERYSTATE="npx --yes everystate"
fi

run_pass() {
  local spec="$1"
  local cfg="${2:-}"
  echo "==> PASS check: ${spec} ${cfg}"
  if [[ -n ${cfg} ]]; then
    ${EVERYSTATE} -workers auto -config "${cfg}" "${spec}"
  else
    ${EVERYSTATE} -workers auto "${spec}"
  fi
}

run_expect_fail() {
  local expected_exit="$1"
  local cfg="$2"
  local spec="$3"
  echo "==> MUTATION-KILL check (expect exit ${expected_exit}): ${cfg} (${spec})"
  set +e
  ${EVERYSTATE} -config "${cfg}" "${spec}"
  local rc=$?
  set -e
  if [[ ${rc} -ne ${expected_exit} ]]; then
    echo "error: expected exit ${expected_exit} for ${cfg}, got ${rc}" >&2
    exit 1
  fi
}

run_pass tla/Back9MuxFlowControl.tla tla/Back9MuxFlowControl.cfg
run_expect_fail 12 tla/Back9MuxFlowControlBrokenOverflow.cfg tla/Back9MuxFlowControl.tla
run_expect_fail 12 tla/Back9MuxFlowControlBrokenControlStarvation.cfg tla/Back9MuxFlowControl.tla

echo "==> All TLA+ verification checks passed."
