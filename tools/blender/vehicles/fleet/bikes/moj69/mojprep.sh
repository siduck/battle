#!/usr/bin/env bash
until [ $(free -m | awk '/Mem/{print $7}') -gt 4000 ]; do sleep 30; done
here=$(cd "$(dirname "$0")" && pwd)
work=${WORK:-/home/siduck/ssd/veh-bike19}
out=${OUT:-$work/full/moj69}
rm -rf $out
cd $work
env BIKE=moj69 FLIP=1 NO_SCALE=1 NO_SHIFT=1 KEEP_X=1 TYRE=fit AXLES="-0.5685,0.304,0.304;0.8014,0.302,0.302" RIM=0.226 REPLACE_WHEELS=0.075 CLEAR_FRONT=0.40,0.58,0.42,0.58 FORK_SPREAD=0.10 NO_FENDER=1 LAMP=none \
  FORK="steer,forktube,forkslider" FORK_HEAD="0.245,0.86" BAKE_THREADS=6 "$@" \
  nice -n 10 blender -b --factory-startup --python $here/bikeprep.py -- $work/clean.glb $out > prep.log 2>&1
grep -E "^SOURCE|^ERROR|^AXLES|^REPLACED|^FORK|^SPLIT|CLEARCOAT|Traceback|Error" prep.log | cut -c1-600
