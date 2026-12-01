#!/usr/bin/env bash
# EROS Dev Studio - baseline verification of the upstream fork.
#
# Runs the upstream verification commands one after another (never in
# parallel: this machine must stay usable) and writes a summary with exit
# code and duration for each. Raw logs stay in the output directory.
#
# Usage:
#   eros/scripts/run-baseline.sh [repo-root] [log-dir]

set -uo pipefail

root="${1:-.}"
out="${2:-/tmp/opencode/eros-baseline}"
mkdir -p "$out"
cd "$root" || exit 1

: > "$out/summary.txt"

run() {
  local name="$1"
  shift
  local start end code
  start=$(date +%s)
  "$@" > "$out/$name.log" 2>&1
  code=$?
  end=$(date +%s)
  printf '%s exit=%s seconds=%s\n' "$name" "$code" "$((end - start))" | tee -a "$out/summary.txt"
  return 0
}

run lint npm run lint
run test npm test -- --maxWorkers=4
run build npm run build
run build-lib npm run build:lib

printf 'finished=%s\n' "$(date -Iseconds)" >> "$out/summary.txt"
cat "$out/summary.txt"
