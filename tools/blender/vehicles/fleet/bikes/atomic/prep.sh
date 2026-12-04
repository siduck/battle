#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
for i in $(seq 1 120); do a=$(free -m | awk '/Mem/{print $7}'); [ $a -gt 4000 ] && break; sleep 30; done
cd /home/siduck/ssd/bike17
out=${OUT:-/home/siduck/ssd/bike17/full/atomic}
env BIKE=atomic BIKE_LENGTH=2.25 PITCH=0.85 TYRE=fit AXLES="-0.7855,0.3412,0.3405;0.7686,0.3576,0.3571" FORK_HEAD="0.5077,1.0111" FORK_RAKE=0.4036 WHEEL_MATS=bikeTire ISLAND_HALF=0.08 LAMP=none BAKE_THREADS=6 DROP=pGear3 \
  FORK=objects FORK_OBJECTS=polySurface3,polySurface4,polySurface5,polySurface6,pCylinder9,pCylinder4,polySurface7,polySurface8,pCube11 \
  PROBE=polySurface3,polySurface4,pCylinder4,polySurface9,polySurface2 "$@" \
  nice -n 10 blender -b --factory-startup --python "$here/bikeprep.py" -- ~/ai/models/picks/bikes/17-sci-fi-motor-cycle/src/scene.gltf $out > ${LOG:-prep.log} 2>&1
grep -E "^SPLIT |FORK|SOURCE|ERROR metres|AXLES|PROBE|DROP|Traceback|Error" ${LOG:-prep.log} | cut -c1-600
