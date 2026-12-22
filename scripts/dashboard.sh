#!/usr/bin/env bash
# Starts the live Ai-SDLC project dashboard.
# Usage: dashboard.sh [--port 4321] [--project <dir>] [--open]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec node "$HERE/dashboard.mjs" "$@"
