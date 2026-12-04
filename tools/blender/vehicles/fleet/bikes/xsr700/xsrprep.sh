#!/usr/bin/env bash
set -eu
work=$1
src=${XSR_DIR:-$HOME/ai/models/picks/bikes/14-272-yamaha-xsr700/src}
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work/xsr"
XSR="$(cat "$here/xsrpre.json")" blender -b --factory-startup --python "$here/xsrpre.py" -- "$src/scene.gltf" "$work/pre.glb"
env BIKE=xsr BIKE_LENGTH=2.0628 TYRE=none LAMP=none BAKE_THREADS=6 \
	AXLES="-0.762,0.30,0.30;0.723,0.315,0.315" \
	REPLACE_WHEELS=0.11 REPLACE_REAR=0.105 REPLACE_REAR_X=-0.14,0.22 REPLACE_SKIP=arm,steer_ REPLACE_REACH_F=1.22 REAR_CLEAR= \
	CLEAR_FRONT="0.617,0.66,0.594,0.72" FORK_X=0.1 FENDER="0.5,0.51,0.53" \
	WHEEL_LOOK='{"1":{"width":0.06,"height":0.084,"cast":10,"rim_half":0.048,"hub_half":0.072,"discs":[[0.141,2]],"rim":[0.016,0.017,0.019],"hub":[0.05,0.052,0.055],"segments":48},"2":{"width":0.09,"height":0.099,"cast":10,"rim_half":0.07,"hub_half":0.09,"discs":[[0.1225,-1]],"rim":[0.016,0.017,0.019],"hub":[0.05,0.052,0.055],"segments":48,"sprockets":[[0.105,1,0.1]]}}' \
	FORK="steer,forktube,forkslider,frontfender" FORK_ALL=1 FORK_HEAD="0.482,1.0" \
	blender -b --factory-startup --python "$here/bikeprep.py" -- "$work/pre.glb" "$work/xsr"
