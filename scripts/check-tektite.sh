#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  fmt)
    for source in bins/*.tek crates/*/src/*.tek tests/*.tek; do
      tektite fmt --check "$source"
    done
    ;;
  lint)
    for source in bins/*.tek; do
      tektite check --allow-sys-raw "$source"
      tektite lint --json "$source" | python3 -c '
import json, sys
bad = [d for d in json.load(sys.stdin) if d.get("severity") != "note"]
for diagnostic in bad:
    print(sys.argv[1], diagnostic, file=sys.stderr)
sys.exit(bool(bad))
' "$source"
    done
    ;;
  *) echo "Usage: $0 fmt|lint" >&2; exit 2 ;;
esac
