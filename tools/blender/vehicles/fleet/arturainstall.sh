#!/usr/bin/env bash
set -eu
work=$1
dest=$2
src=${ARTURA_DIR:-$HOME/ai/models/artura}
gltfpack=${GLTFPACK:-$HOME/.cache/df-patches/tools/gltfpack/gltfpack}
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../.." && pwd)

rm -rf "$dest"
mkdir -p "$dest"
cp "$work"/{body,wheel,wheelR}.{nrm,mat}.png "$dest/"
cp "$src/license.txt" "$dest/license.txt"

for part in body body.lod2 body.lod3 wheel wheelR; do
	"$gltfpack" -i "$work/$part.glb" -o "$dest/$part.glb" -noq -kn -km -kv -v | grep "^output: .*triangles"
done

"$gltfpack" -i "$work/body.bare.glb" -o "$dest/body.lod1.glb" -noq -kn -km -kv -si "${LOD1_RATIO:-0.34}" -se 0.05 -v | grep "^output: .*triangles"

export PYLIB=${PYLIB:-$HOME/.cache/battle/pylib}
python3 "$repo/tools/etcpack.py" "$dest"
python3 "$here/pbrpack.py" "$dest"/{body,wheel,wheelR}.{nrm,mat}.png
du -sh "$dest"
