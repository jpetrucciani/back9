#!/usr/bin/env bash
set -euo pipefail

out="$(nix-build --no-out-link -A pkg)"
for name in fore wedge hook chip slice fairway scramble back9-stub; do
  bin="$out/bin/$name"
  "$bin" --version
  "$bin" --completions bash >/dev/null
  "$bin" --manpage >/dev/null
  if [[ $(uname -s) == Linux ]]; then
    # The dev shell provides musl ldd, whose output differs from glibc's.
    description="$(file -L "$bin")"
    if [[ $description != *"statically linked"* && $description != *"static-pie linked"* ]]; then
      echo "Expected a static binary: $description" >&2
      exit 1
    fi
  fi
done
"$out/bin/back9-stub" --mode fore
"$out/bin/fore" --stub "$out/bin/back9-stub" --mount "$PWD"
