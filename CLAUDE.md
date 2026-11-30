# Dronefire

Zig 0.17 + raylib 6 FPS for Linux and Android (GLES 3). The Android test device is a Xiaomi Pad 6
(Adreno 650, 120 Hz).

## Performance engineering (required)

Performance is a feature here, not a later pass. These rules are permanent:

- **Checklist first.** Before writing code that runs per frame or adds content (rendering,
  shaders, maps, props, vehicles, bots, effects, physics, UI, networking), load the
  `dronefire-performance` skill and answer its pre-implementation checklist in your plan. For
  shaders, render targets, MSAA, clears or textures on Android, also load `gles-mobile-gpu`.
- **Targets:**
  - the device's full refresh rate (8.3 ms at 120 Hz)
  - under 300 MB RAM on Android
  - per-map asset budgets as listed in the skill
- **Measure on the device.** After any change to rendering, maps or assets, measure on the
  tablet and report before and after numbers. A change that lowers FPS or raises memory is a
  bug, not a trade-off.
- **Never brute force.** No per-entity loops over all world pieces, props or placements. Use the
  spatial grid. Everything drawn is frustum-culled, occlusion-culled where possible, and
  distance-limited.
- **raylib does not optimise for you.** No culling, no batching. `DrawMeshInstanced` creates a
  VBO per call. `UpdateModelAnimation` can fall back to CPU skinning. Use the project's own paths
  listed in the skill.
- **Regenerate visibility after map changes:** run `tools/pvs.sh` and commit
  `src/client/assets/pvs/*.bin`.
- **Never trade looks for speed:**
  - no Low mode
  - no hardcoded resolution caps
- **Lighting:** sun plus hemisphere fill, plus static sun shadows baked once per map load. More
  effects (better shadows, cheap bloom) are welcome when they hold FPS on the phones and don't
  grow the download much. Measure before keeping them.
- **Low-end check:** the Samsung A21s (Mali-G52, 60 Hz) is the litmus device. Every finished map
  must hold 60 FPS on it.

## Making assets

New buildings, props, weapons and vehicles are made with the project's own Blender toolkit, not
downloaded packs: load the `dronefire-assets` skill. Every asset is a recipe in
`tools/blender/assets/`, built from `tools/blender/kit/dfkit.py`, previewed, checked against its
triangle budget, and verified in the game with `DF_ASSET`.

**Art direction: our own painted, stylised mid-poly look. It must NOT look like Synty POLYGON.**
- **No flat colour anywhere.** Every surface gets a painted material layer from
  `src/client/matlib.zig` (see `~/.cache/df-patches/look/LAYERS.md`) or a soft multi-shade blend.
  The quality bar is the game's own road and grass textures.
- **Natural colours.** Weathered materials are dusty; fresh paint, signs, glass, water and fabric
  can be clean and vivid. Never uniform candy saturation, never smeared wedge gradients.
- **Detail only where it reads,** at small triangle cost: frames, recesses, sills, trims, caps,
  overhangs, pipes, signs.
- **Maps:** distinct landmarks, open play space, no dense repetitive filler, nothing floating, no
  pointy grass.
- **Content:** no faces or animals, no religious symbols, no decorative non-drivable vehicles.
- **References:** when the user gives reference images or links, study them before building.
  They are lessons, never assets to copy.

An asset that looks like a basic Blender tutorial model is not finished.

## Other rules

- Desktop game test runs: either a private Xvfb (`~/.cache/df-patches/xvfb/Xvfb :NN -screen 0 1280x720x24 -nolisten tcp`, pick your own display number 50 to 99, kill it when done; llvmpipe, so correctness and screenshots only), or, preferred, the user's real display on the RX 6600: `DISPLAY=:1 DRI_PRIME=1 DF_HIDDEN=1 DF_TEST=1 DF_MUTE=1` for screenshot runs (without `DRI_PRIME=1` it renders on the integrated GPU). A visible `DF_TEST` window on workspace 2 never finishes while the user is on another workspace, so drop `DF_HIDDEN` only when the user is watching workspace 2. Run games through `tools/gamelock.sh`, capture only with the game's own screenshot hooks, never the X screen, kill only processes you started, use `nice -n 19`. FPS is measured on the A21s, not the PC.
- Never build into the default `zig-out`: the user plays from it, and swapping its files under a running game crashes it. Always pass your own `-p ~/.cache/df-patches/<name>/out` (on disk, never under /tmp: /tmp is a 16 GB tmpfs shared by every agent and filled up once).
- Map building rules live in `MAPS_HOWTO.md`.
