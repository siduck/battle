#!/usr/bin/env bash
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
scan="$repo/tools/tracks/scan"
work=${WORK:-$HOME/.cache/df-patches/race/work/t6}
source=${SOURCE:-$HOME/.cache/df-patches/trackmeasure/t6/scene.gltf}
mkdir -p "$work"
cd "$work"
[ -f scan.npz ] || python3 -I "$scan/export_npz.py" "$source" 15.5 scan.npz
[ -f ortho.npy ] || {
	"$repo/tools/blenderlock.sh" env PATH=/usr/bin:/bin blender -b --factory-startup --python "$scan/blender_ortho.py" -- "$work/scan.npz" "$work/ortho" -232 -172 232 172 0.05 2048
	python3 -I "$scan/stitch.py" ortho
}
python3 -I "$scan/dsm.py" . 0.25 -232 -172 232 172
python3 -I "$scan/ground.py" .
python3 -I "$scan/route.py" . "$here/route.json"
python3 -I "$scan/field.py" . "$here/track.json"
python3 -I "$scan/fieldpack.py" . "$repo/src/shared/maps/t6_field.bin" "$repo/src/shared/maps/t6_route.zig" "$here/track.json"
near="$repo/tools/tracks/near"
python3 -I "$near/near.py" . "$here/near.json" --mask
python3 -I "$scan/clean.py" . "$here/clean.json"
[ -f "$repo/src/client/assets/tracks/near/g0.etc" ] || python3 -I "$near/textures.py"
cp "${NEAR_SRC:-$HOME/.cache/df-patches/race/near}/render/canopy_tile.png" canopy_tile.png
python3 -I "$scan/backdrop.py" . "$here/track.json" canopy_tile.png
python3 -I "$scan/chunks.py" "$work/clean.npz" "$repo/src/client/assets/tracks/t6" --route "$work/route.json" --cell 80 --scale 0.45 --far 0.25 --etc-half
python3 -I "$near/near.py" . "$here/near.json" "$repo/src/client/assets/tracks/t6/near.bin"
python3 -I "$scan/season.py" "$repo/src/client/assets/tracks/t6" "$repo/src/client/assets/tracks/t6" 0 --etc-half
echo "after zig build: DF_MAP=t6 DF_MUTE=1 DF_PVSGEN=src/client/assets/pvs <prefix>/bin/dronefire"
