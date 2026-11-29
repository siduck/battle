# Performance: guns on soldiers

Full matches put 16 bots on screen, and each bot carries a gun. On the Samsung A21s (Mali-G52) those guns were the largest remaining cost: the gun models are 3k to 45k triangles each and split into 2 to 15 meshes, and the optic on top adds another 3 to 6 meshes. Every mesh is its own draw call. This page explains what the game does about it.

## Three versions of every third-person gun

`render.drawGunBare` draws the guns that bots, remote players and riders hold. It picks one of three versions by how many pixels the gun covers on screen (`gfx.pixelSize`: gun length divided by distance and the size of one pixel). Zoom and screen resolution are therefore included.

| Gun on screen | Gun drawn | Optic drawn |
|---|---|---|
| 32 px or more | `Art.bare`: the full model, merged into one draw | `optic_bare`: the full optic, one draw |
| 16 to 32 px | `Art.lods[0]`: simplified, one draw, no texture | `optic_lods[0]`: simplified, one draw |
| under 16 px | `Art.lods[1]`: simplified more, one draw | none |

A 0.7 m rifle on the A21s (720 px tall screen) switches at about 10 m and 20 m. On a taller screen it switches further away, so it always happens at the same size in pixels.

The thresholds are `gunart.full_pixels` and `gunart.optic_pixels`. On Android you can change them live for testing:

```
adb shell setprop debug.df.gunpx 0         # never simplify
adb shell setprop debug.df.gunpx 100000    # always simplified
adb shell setprop debug.df.opticpx 0       # keep the optic at every distance
adb shell setprop debug.df.gunpx "''"      # back to the defaults (32 and 16)
```

The game rereads them every 2 seconds.

The first-person viewmodel and guns lying on the ground keep using `Art.body`, the original model with all its meshes. This is on purpose: the reload animation moves the magazine mesh on its own, so the viewmodel must keep its parts.

## One draw per gun (`src/client/merge.zig`)

`merge.one(model, stem)` returns a copy of a model with all meshes merged into one mesh and one material. It never changes or frees the source model.

- Each mesh's material colour is multiplied into its vertex colours. The lit shader multiplies vertex colour, material colour and texture, so the result is the same.
- If several materials have textures, their textures are put side by side into one atlas texture (2, 3, 4 or 8 tiles), and each mesh's texture coordinates are moved into its tile. Meshes without a texture point at a white tile.
- On Android the textures are ETC2 files (`<gun>.m<N>.etc`). `etc.atlas` builds the atlas by copying the compressed 4x4 blocks, mip level by mip level, so the pixels are exactly the original ones. When one tile has alpha and another does not, the opaque tiles get a fully opaque alpha block. Mip levels stop where a tile would get smaller than 4x4.
- On desktop the textures are read back with `LoadImageFromTexture` and copied into an RGBA image.
- It gives up and returns the source model unchanged when the merge is not safe: texture coordinates outside 0 to 1, tiles of different sizes, more than 8 textures, more than 65535 vertices, or (Android) a texture that has no `.etc` file.

Melee weapons (blades) also get a merged copy, but no simplified versions; they are small already.

## Simplified guns (`tools/gunlod.sh`)

```
tools/gunlod.sh
```

This writes `Mid_<name>.lod1.glb`, `.lod2.glb` and the same for `Optic_*.glb` next to the source files in `src/client/assets/guns/`. Rerun it after changing or adding a gun model, and commit the new files.

- `tools/meshlod/gunlod.py` reads every mesh of the gun, multiplies vertex colour, material colour and the texture colour under each vertex into one vertex colour, then simplifies with meshoptimizer (the same code as the prop LODs in `tools/meshlod/meshlod.py`).
- The allowed error is a share of the gun's size: 0.4% for lod1 and 1.2% for lod2 (`GUN_ERRORS="0.004 0.012"`). At the pixel sizes where they are used, that is less than a third of a pixel.
- `tools/meshlod/png.py` decodes the textures (plain Python and numpy, no extra packages).
- Only `Mid_*` guns get versions; the bayonet and blades are a few hundred triangles.
- The game loads the files with the same scale, centre and orientation as the full model (`gunart.measure` and `gunart.place`), so they line up exactly.

The simplified guns have no texture, so painted details (stripes, small decals) become vertex colours. At 32 px and less, those details are a pixel or two wide anyway.

## Soldiers

The soldier is one skinned mesh with one material (about 2.5k triangles), so each soldier is one draw. There is no extra kit to draw (`Rig.gear` is true for the current model). A simplified soldier would save very little, so there is none.

## Numbers (Samsung A21s, full match with 16 bots, Nov 29 2026)

Same session, same tree, before and after this change:

| Map | FPS before | FPS after | 1% low before | 1% low after | Triangles before | after | Draws before | after |
|---|---|---|---|---|---|---|---|---|
| Suburb (japan) | 57.3 | 59.1 | 37.9 | 42.8 | 240k | 173k | 136 | 102 |
| Construction | 58.8 | 59.9 | 40.6 | 46.1 | 263k | 162k | 137 | 92 |
| Alpine | 59.9 | 59.9 | 51.5 | 52.7 | 226k | 111k | 163 | 93 |
| Lab | 59.8 | 59.9 | 46.2 | 47.1 | 249k | 158k | 162 | 115 |
| Forest | 59.9 | 59.9 | 48.7 | 54.5 | 202k | 107k | 142 | 84 |
| Islands | 58.6 | 59.9 | 37.7 | 45.8 | 201k | 139k | 137 | 98 |
| Desert | 59.4 | 59.9 | 40.7 | 54.7 | 278k | 180k | 137 | 88 |
| Racing | 59.9 | 59.9 | 50.3 | 48.9 | 139k | 107k | 110 | 87 |
| Coast | 59.7 | 59.9 | 47.4 | 52.4 | 221k | 142k | 150 | 106 |

Memory (PSS in a Suburb full match) went from 86 to 92 MB: the merged third-person copies sit next to the viewmodel's original models, and textured guns keep both their own textures and an atlas.

What is left on Suburb is not the guns. With every gun forced to the smallest version and no optics (`gunpx`/`opticpx` 100000), the full match does not get faster. With soldiers turned off (`debug.df.skip 32`) it reaches 59.9.

The 1% low in a full match is the average of its 5 slowest frames (450 measured frames), so a single missed frame moves it by several FPS. Construction and Forest were each run 7 times: their slowest frames were 18 to 33 ms, and at most one frame per match went over 25 ms. These are single missed vsyncs, not repeated stutters. Logging which gun version each bot used showed no hitch when a gun version was drawn for the first time.
