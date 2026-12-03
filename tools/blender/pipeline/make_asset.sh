#!/bin/sh
set -e
usage() {
	echo "usage: make_asset.sh [--class character|vehicle|weapon|prop] [--size metres] <name> <mesh.glb> [front.png [back.png left.png right.png]]" >&2
	exit 2
}
class=character
size=
while [ $# -gt 0 ]; do
	case $1 in
	--class) class=$2; shift 2 ;;
	--size) size=$2; shift 2 ;;
	-*) usage ;;
	*) break ;;
	esac
done
[ $# -ge 2 ] || usage
name=$1
mesh=$(realpath "$2")
shift 2
here=$(cd "$(dirname "$0")" && pwd)
tree=$(cd "$here/../../.." && pwd)
work=${WORK:-$HOME/.cache/df-patches/assets/$name}
out=$work/out
shots=$work/shots
review=${REVIEW:-$HOME/review}
log=$work/log
times=$work/times
mkdir -p "$work" "$out" "$review"
: >"$log"
: >"$times"
views=
for kind in front back left right; do
	[ $# -gt 0 ] || break
	case $1 in
	*=*) views="$views $1" ;;
	*) views="$views $kind=$(realpath "$1")" ;;
	esac
	shift
done
export CLASS=$class
[ -n "$size" ] && export SIZE=$size
if [ "$class" = character ]; then
	export HEIGHT=${SIZE:-1.85}
	export PROXY=$work/proxy.glb
	[ -s "$PROXY" ] || git -C "$tree" show 3a1c06a:src/client/assets/characters/swat.glb >"$PROXY"
fi
now() {
	date +%s.%N
}
step() {
	label=$1
	shift
	t0=$(now)
	if ! "$@" >>"$log" 2>&1; then
		grep -E "STAGE|WARN|QA|Error|Traceback|line [0-9]+" "$log" | tail -20 >&2
		echo "FAILED at $label, full log: $log" >&2
		exit 1
	fi
	t1=$(now)
	echo "$label $(echo "$t1 - $t0" | bc)" >>"$times"
}
blend() {
	env PATH=/usr/bin:/bin nice -n 10 /usr/bin/blender -b --factory-startup --python-exit-code 1 --python "$here/asset.py" -- "$name" "$mesh" "$work"
}
paint() {
	PYTHONPATH=$HOME/.cache/battle/pylib python3 "$here/paint.py" "$name" "$work" "$out" "$tree/src/client/assets/characters/vmhands_swat.jpg" $views
}
qa() {
	python3 "$here/qa.py" "$name" "$out" "$work" "$class" "$tree/src/client/assets/characters/swat.glb"
}
step blender blend
step paint paint
step qa qa
grep -E "^QA (FAIL|warn)" "$log" || true
if [ "$class" = character ] && [ "${SHOTS:-1}" = 1 ] && [ -x "${GAME:-$HOME/.cache/df-patches/charpipe/out}/bin/dronefire" ]; then
	step capture "$here/shots.sh" "$name" "$out" "$shots"
	step sheet python3 "$here/sheet.py" "$shots" "$review/${SHEET:-$name-pipeline}.png" "$name: automatic pipeline" $views
fi
if [ "${INSTALL:-0}" = 1 ]; then
	dest=$tree/src/client/assets/characters
	[ "$class" = character ] || dest=$tree/src/client/assets/${class}s
	mkdir -p "$dest"
	for f in "$out"/*; do
		cp "$f" "$dest/"
	done
	echo "installed into $dest"
fi
echo
echo "stage                     seconds"
grep -h "^STAGE" "$log" | awk '{ printf "  %-22s %7.1f\n", $2, $3 }'
awk '{ printf "%-24s %7.1f\n", $1, $2; s += $2 } END { printf "%-24s %7.1f  (%.1f min)\n", "total", s, s / 60 }' "$times"
echo "outputs: $out"
