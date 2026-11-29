#!/usr/bin/env bash
set -eu
lock=/tmp/claude-1000/blender.lock
need_mb=${NEED_MB:-3500}
exec 9>"$lock"
flock 9
avail=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)
used=$(free -m | awk '/Mem:/ {print $3}')
total=$(free -m | awk '/Mem:/ {print $2}')
if [ "$avail" -lt "$need_mb" ] || [ $((used + need_mb)) -gt 11500 ]; then
	echo "blenderlock: not enough RAM (used ${used} MB, available ${avail} MB), refusing" >&2
	exit 75
fi
exec "$@"
