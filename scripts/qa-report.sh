#!/usr/bin/env bash
# Build <qa-dir>/qa-report.html from test-cases.md + qa-results.jsonl.
# Usage: qa-report.sh <qa-dir>
if [ -z "${1:-}" ] || [ ! -d "$1" ]; then
  echo "usage: qa-report.sh <qa-dir>" >&2
  exit 2
fi
if ! command -v node >/dev/null 2>&1; then
  echo "qa-report: node not found" >&2
  exit 1
fi
exec node "$(cd "$(dirname "$0")" && pwd)/qa-report.mjs" "$1"
