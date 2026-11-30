# Game feel: viewmodel motion, reloads and gun size

Everything that makes the first-person gun move lives in three small files:

| File | What it does |
| --- | --- |
| `src/client/feel.zig` | Walk bob, look sway, strafe tilt, sprint pose, jump and landing, breathing, camera dip and head bob. One `Tuning` struct holds every number. |
| `src/client/reload.zig` | Reload and bolt-cycle animations as small keyframe tables, one per weapon kind. |
| `src/client/gunmag.zig` | Finds the magazine inside a gun model at load time so the first-person reload can move it. |

`render.zig` applies the results (`gunPose`, `moved`, `drawViewGun`, `reloadItems`), and `game.zig` calls `g.feel.update(...)` once per frame from `Game.update`.

## Rules

- **Visual only.** Nothing here touches `Game.view()`, so shots, tracers and aim assist use the same eye and direction as before. The camera dip and head bob are applied in `render.camera`, after the aim has been taken.
- **Frame-rate independent.** Smoothing uses `1 - exp(-dt * rate)`, and springs (`feel.Spring`) are stepped in fixed 1/240 s slices, so 30, 60 and 120 FPS look the same.
- **Aiming stays steady.** Every offset is multiplied by `calm = 1 - (1 - ads_keep) * ads`. At full ADS only 7% of the motion is left, and sprinting is off.
- **Cheap.** A few springs and sin/cos per frame, no allocations. Reload parts reuse meshes already on the GPU.

## How the motion is built

`feel.gun(state, g.bob)` returns an `Offset`:

| Field | Space | Meaning |
| --- | --- | --- |
| `x`, `y`, `z` | view | slide right, up and forward (metres) |
| `pitch`, `yaw`, `roll` | around the eye | turn the whole viewmodel like a second, lagging camera |
| `cant`, `tip`, `rise` | around the gun's grip | roll, yaw and pitch of the gun itself |

`render.moved` applies them in that order: the gun turns around its grip, then around the eye, then slides.

- **Walk bob:** a figure 8. `x = cos(phase)` and `y = -cos(2 * phase)`, so the gun dips at each footstep and swings side to side once per two steps. `phase` is `g.bob`, which also drives footsteps in `audio.zig` (one step every pi), so sound and bob stay in sync. Sprinting multiplies the bob by `sprint_bob`.
- **Look sway:** the turn speed (rad/s) times `sway_gain`, clamped to `sway_max`, is the target for an under-damped spring (`sway_hz`, `sway_damping`). The gun lags behind fast turns and springs back with a small overshoot. This is the main weight cue.
- **Strafe tilt:** sideways speed rolls the gun toward the move (`strafe_roll`) and slides it the other way (`strafe_shift`).
- **Sprint pose:** blended in by speed above walk speed, only when moving forward on the ground and not aiming. The gun drops, moves toward the centre and cants (`sprint_*`).
- **Jump and landing:** in the air the gun lags vertical speed (`air_lag`). On landing the `lift` spring gets a downward kick sized by fall speed (`land_dip` per m/s, capped at `land_max`), and the camera gets a smaller dip (`camera_land`, capped at `camera_land_max`).
- **Breathing:** a slow sine on height and pitch while standing still.
- **Head bob:** off by default (Settings, Gameplay, "Head bob"). When on, the camera moves up and down by `head_bob_up` with a tiny roll. The landing dip is always on.

## Tuning

All values are in `feel.Tuning`. Distances are metres, angles radians, frequencies Hz.

| Name | Value | Effect |
| --- | --- | --- |
| `bob_side` / `bob_up` | 0.011 / 0.007 | walk bob size |
| `bob_roll` / `bob_yaw` | 0.022 / 0.012 | walk bob rotation |
| `sprint_bob` | 1.9 | bob multiplier at full sprint |
| `sway_gain` / `sway_max` | 0.03 / 0.1 | lag per rad/s of turning, and its limit |
| `sway_hz` / `sway_damping` | 3.2 / 0.5 | sway spring: lower damping, more overshoot |
| `strafe_roll` / `strafe_shift` | 0.075 / 0.014 | strafe tilt |
| `sprint_drop` / `sprint_in` | 0.025 / 0.02 | sprint pose slide |
| `sprint_pitch` / `sprint_tip` / `sprint_cant` | -0.05 / 0.38 / 0.32 | sprint pose turn |
| `air_lag` / `air_max` | 0.0045 / 0.03 | gun lag in the air |
| `land_dip` / `land_max` | 0.006 / 0.06 | gun dip per m/s of fall |
| `camera_land` / `camera_land_max` | 0.003 / 0.035 | camera dip per m/s of fall |
| `head_bob_up` / `head_bob_roll` | 0.012 / 0.0035 | head bob when the setting is on |
| `breath_up` / `breath_pitch` / `breath_rate` | 0.0022 / 0.004 / 1.7 | idle breathing |
| `ads_keep` | 0.07 | share of motion left while aiming |

To try values quickly, edit the defaults and rebuild; nothing else needs to change.

## Reloads

`reload.zig` holds one keyframe table per kind. Each `Key` has a time `t` (0 to 1 across the reload), a gun `Offset`, an `item` position (gun space: x right, y up, -z toward the muzzle) and `hand` (0 = off-hand away, 1 = on the item). `reload.play` blends neighbouring keys with smoothstep.

| Kind | Used for | What happens |
| --- | --- | --- |
| `mag` | rifles, SMGs, DMRs, LMGs, snipers, box-mag shotguns | gun tilts toward the camera, the off-hand pulls the mag down and away, brings it back, slaps it in. From empty, a charging pull follows (`charge`). |
| `pistol` | pistols | the same mag swap, then a slide release kick from empty (`slide`). |
| `shells` | tube shotguns | the gun rolls the loading port up, the hand pushes one shell per missing round (up to 4), then a pump. |
| `rocket` | Boomer | the gun lifts, the off-hand brings a warhead (the rocket projectile mesh) to the muzzle and pushes it in. |
| `bolt` | snipers with `interval >= 0.8` | after each shot the hand works the bolt while `cooldown` runs. |
| `simple` | anything else | a plain dip. |

Timing comes from the real reload: `feel.State` records `reloading` when a reload starts, so rarity speed-ups stay in sync.

Reload sounds follow the same phase. `audio.reloadCues` lists, per kind, the point in the reload (0 to 1) where each sound plays: mag out, mag in and slap for `mag`; mag out, mag in and slide release from empty for `pistol`; one shell per missing round, then the pump, for `shells`; slide in and seat for `rocket`; bolt open and close for `bolt`. If you move a key in a table here, move its cue in `audio.zig` too.

To add a kind, write a table, add it to `Kind`, `kind()` and `sample()`, and give it an anchor in `render.reloadAnchor` (where the item sits on the gun).

### Magazine split

`gunmag.split` runs once per gun at load, before CPU vertex data is dropped. It reads the GLB's JSON and marks every mesh whose material, node or mesh name contains `clip`, `magazine`, `magbox` or `cartridge`. The marked meshes become `Art.mag.part`, the rest `Art.mag.frame`; both share the original GPU meshes, so no memory is added. Only the first-person view uses them. Third-person guns still draw the merged `Art.bare`.

Guns made of one mesh (Nine, Longshot and others) have no `mag`; their reload moves the gun and the hand without a separate magazine. Naming the magazine part `Clip` or `Magazine` in Blender is enough to make a new gun's mag move.

## Gun size

All guns are scaled at load in `gunart.targetLength` by class, so every weapon of a class has the same overall length (the model's long axis is fitted to `targetLength * 0.85`). The soldier is 1.80 m tall (`soldier.glb` is 1.90 m at scale 0.95).

| Class | Before | After | Real-world reference |
| --- | --- | --- | --- |
| pistol | 0.20 m | 0.20 m | 0.19 to 0.20 m |
| SMG | 0.39 m | 0.58 m | 0.55 to 0.70 m |
| rifle | 0.61 m | 0.88 m | 0.85 to 1.00 m |
| DMR | 0.68 m | 0.95 m | 1.0 m |
| sniper | 0.83 m | 1.11 m | 1.1 to 1.2 m |
| shotgun | 0.66 m | 0.94 m | 0.95 to 1.05 m |
| LMG / special / launcher | 0.70 m | 0.98 m | 0.95 to 1.05 m |

Dropped and thrown guns are drawn at 0.7 of their scale (pistols and blades at 1), so they look as large on the ground as before.

Third-person guns are held by the grip: `soldier.zig` places the gun so that the grip point (`render.gripDepth`, 30% of the length from the stock, 25% for pistols) sits in the hand. Before, the stock end sat 12 cm in front of the hand, so the whole gun floated ahead of the soldier.

### First-person framing

The viewmodel has its own 54 degree projection (`gfx.viewmodelProjection`), widened on screens narrower than 16:9 so phones and monitors frame the gun the same. Placement is in `render.zig`:

| Variable | Value | Meaning |
| --- | --- | --- |
| `vm_reach` | -0.12 | long guns sit 12 cm closer, so the stock leaves the frame |
| `vm_down` | -0.015 | long guns sit 1.5 cm higher, so the hand on the grip shows |
| `yaw_side` | 0.26 | the gun points in toward the centre |
| `pistol_reach` | 0.1 | pistols sit a little further out |

The target is a rifle entering from the lower-right corner, the barrel reaching toward the centre (about 40 to 45% of the screen width), the sight just below and right of the crosshair. The `DF_VMREACH`, `DF_VMDOWN`, `DF_VMYAW` and `DF_PREACH` environment variables override these for quick tests.
