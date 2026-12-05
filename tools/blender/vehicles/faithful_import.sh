#!/usr/bin/env bash
set -eu
name=${1:?usage: faithful_import.sh <vehicle dir name, e.g. trevita> [out dir]}
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
out=${2:-$repo/src/client/assets/cars/$name}
models=${MODELS:-$HOME/ai/models}
src=$(awk -v n="$name" '$1 == n { print $2 }' "$repo/tools/cars/sources.txt")

if [ -z "$src" ] || [ "$src" = "-" ]; then
	echo "$name: no source listed in tools/cars/sources.txt" >&2
	exit 2
fi

gltf=$(find "$models/$src" -maxdepth 2 -name scene.gltf | head -1)
[ -n "$gltf" ] || { echo "$name: no scene.gltf under $models/$src" >&2; exit 2; }

read -r front rear class < <(python3 -I - "$repo" "$name" <<'EOF'
import re, sys
repo, name = sys.argv[1:3]
fleet = open(f"{repo}/src/client/fleet.zig").read()
kind = int(re.search(r'\.kind = (\d+), \.dir = "' + re.escape(name) + '"', fleet).group(1))
veh = open(f"{repo}/src/shared/vehicle.zig").read()
axles = veh[veh.index("pub const axles"):]
rows = re.findall(r"\.\{ \.\{ \.x = ([-\d.]+), \.y = ([-\d.]+), \.z = ([-\d.]+) \}, \.\{ \.x = ([-\d.]+), \.y = ([-\d.]+), \.z = ([-\d.]+) \} \}", axles)
specs = re.findall(r'^    \.\{ \.name = "[^"]+"(, \.class = \.bike)?', veh[veh.index("pub const specs"):veh.index("pub const count")], re.M)
r = rows[kind]
print(",".join(r[:3]), ",".join(r[3:]), "bike" if specs[kind] else "car")
EOF
)

if [ "$class" = bike ]; then
	echo "$name: bikes need a wheelF/wheelR/fork split that faithful.py does not do yet" >&2
	exit 3
fi

work=$(mktemp -d "$HOME/ssd/fast/faithful-$name.XXXX")
python3 -I "$repo/tools/cars/faithful.py" "$gltf" "$work" --front="$front" --rear="$rear" ${FAITHFUL_ARGS:-} | tee "$work/report.json"
mkdir -p "$out"
find "$out" -maxdepth 1 -type f \( -name '*.glb' -o -name '*.png' -o -name '*.etc' \) -delete
cp "$work"/*.glb "$work"/*.png "$out/"
lic=$(find "$models/$src" -maxdepth 2 -name license.txt | head -1)
[ -z "$lic" ] || cp "$lic" "$out/license.txt"
export PYLIB=${PYLIB:-$HOME/.cache/battle/pylib}
python3 "$repo/tools/etcpack.py" "$out" > /dev/null
python3 "$repo/tools/blender/vehicles/fleet/pbrpack.py" "$out"/{body,wheel,wheelR}.{nrm,mat}.png > /dev/null
rm -rf "$work"
du -sh "$out"
