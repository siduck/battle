#!/usr/bin/env bash
until [ $(free -m | awk '/Mem/{print $7}') -gt 4000 ]; do sleep 30; done
cd /home/siduck/ssd/veh-bike15
out=${OUT:-/home/siduck/ssd/veh-bike15/full/bonnie}
rm -rf $out
env BIKE=bonnie BIKE_LENGTH=2.145 KEEP_X=1 TYRE=fit AXLES="-0.778,0.318,0.318;0.672,0.321,0.321" REPLACE_WHEELS=0.075 CLEAR_FRONT=0.52,0.6,0.631,0.62 LAMP=none \
  FORK="steer,forktube,forkslider,frontfender" FORK_HEAD="0.455,0.9" BAKE_THREADS=6 "$@" \
  nice -n 10 blender -b --factory-startup --python /home/siduck/.cache/df-patches/veh-bike15/tree/tools/blender/vehicles/fleet/bikeprep.py -- /home/siduck/ssd/veh-bike15/clean.glb $out > prep.log 2>&1
grep -E "^SOURCE|^ERROR|^AXLES|^REPLACED|^FORK|^SPLIT|CLEARCOAT|Traceback|Error" prep.log | cut -c1-600
