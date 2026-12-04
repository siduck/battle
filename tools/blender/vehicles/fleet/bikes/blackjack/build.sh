#!/usr/bin/env bash
set -eu
src=$1
work=$2
here=$(cd "$(dirname "$0")" && pwd)
blender -b --factory-startup --python "$here/prep0.py" -- "$src" "$work/p0" "$here/cfg.json"
read -r axles head < <(python3 -I -c "import json,sys;g=json.load(open(sys.argv[1]));f,r=g['front'],g['rear'];print(f'{f[1]:.4f},{f[2]:.4f},{g[\"rf\"]:.4f};{r[1]:.4f},{r[2]:.4f},{g[\"rr\"]:.4f} {g[\"head\"][1]:.4f},{g[\"head\"][2]:.4f}')" "$work/p0/geom.json")
env BIKE=mash KEEP_FRAME=1 TYRE=fit AXLES="$axles" HEAD="$head" REPLACE_WHEELS=0.075 REPLACE_REACH=1.05 LAMP=none FORK_MATS=textured_fork RIM_COLOURS="0.3,0.17,0.07;0.03,0.03,0.035" FENDER=48,145,0.028,0.058 BIKE_LENGTH=1.95 \
	blender -b --factory-startup --python "$here/../bikeprep.py" -- "$work/p0/clean.gltf" "$work/full"
ETC_MAX=2048 "$here/../bikeinstall.sh" "$work/full" "$here/../../../../../src/client/assets/cars/blackjack"
