#!/usr/bin/env bash
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)

env PATH=/usr/bin:/bin BPYLIB="${BPYLIB:-$HOME/.cache/battle/bpylib}" ONLY="${ONLY:-}" SHEETS="${SHEETS:-}" nice -n 19 "$root/tools/blenderlock.sh" blender -b --factory-startup --python-exit-code 1 --python "$root/tools/blender/scifi/build.py" 2>&1 | grep -E "^(BUILT|TRIS)|Error|Traceback|File \"|line [0-9]" || true
du -sh "$root/src/client/assets/props/scifi"
