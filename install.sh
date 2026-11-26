#!/usr/bin/env bash
# Put `corral` on PATH, then run `corral install`, which asks before each change.
# Extra arguments are passed through (e.g. --dry-run, --yes).
set -euo pipefail
repo=$(cd "$(dirname "$0")" && pwd)
exec "$repo/bin/corral" install "$@"
