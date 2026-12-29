# ACM Manual (v0.1.0)

## 1. Entity Pools (`acm.entity`)
Default capacities:
- `player = 4`, `enemy = 128`, `pbullet = 256`, `ebullet = 1024`, `pickup = 64`, `particle = 512`, `fx = 64`.

Overflow policies:
- `"drop_new"`: returns `nil, "pool_full"` and increments `pools.dropped[kind]`.
- `"warn_drop"`: same as `"drop_new"`, also increments `pools.warned[kind]`.
- `"overwrite_oldest"`: recycles the oldest active slot (`_spawn_seq`).

Always remove entities with `pools:kill(ent)` and finalize with `pools:flush()` at the end of the tick so active iteration stays safe.

## 2. Animation FSM (`acm.anim`)
- `anim.define_sheet(id, { tw, th, cols, rows, pivot_x, pivot_y })` or `{ frames = { {x,y,w,h}, ... } }`.
- `anim.define(set_id, { idle = { frames={1,2}, fps=8, loop="loop" }, hit = { ..., loop="once", next="idle" }, die = { ... } })`.
- Priority order: `die (40) > hit (30) > move (20) > idle (10)`. Calling `set_state` with the current state is a no-op unless `force = true`.

## 3. Collision (`acm.collision`)
- Shapes: `"circle"`, `"aabb"`, or mixed `circle ↔ aabb`.
- Bitmask groups: `player=1, enemy=2, pbullet=4, ebullet=8, pickup=16, solid=32`.
- Broadphase: uniform grid (`cell_size = 64` default), automatically bypassing grid build when `na * nb <= 512`.
- High-speed tunneling: `collision.overlap(a, b)` automatically substeps fast circles when displacement exceeds `2 * min_r`.

## 4. Bullet Patterns (`acm.bullets`)
Supported `spec.pattern` values:
- `"aimed"`: single shot toward `(target_x, target_y)` or along `angle_deg`.
- `"fan"`: `count` shots evenly across `spread_deg`.
- `"ring"`: `count` shots across `360°`.
- `"spiral"`: ring shot advancing `emitter_state._spiral_phase` by `phase_step_deg`.
- `"wave"`: sinusoidal lateral sway (`wave_amp`, `wave_freq`).

## 5. Particles (`acm.particles`)
Ring-buffer emitter (`max = 512` default). Overwrites oldest active particle on overflow and tracks `overflow_count`. Supports gravity, drag, size/alpha interpolation, and `Alpha`/`Add` blend modes.

## 6. Tilemap & Camera (`acm.tilemap`)
- `new_camera({ w, h, world_w, world_h, scroll_vx, scroll_vy })`: `follow(ent)`, `shake(mag, dur)`, `update(dt, rng)`, `render_pos()`.
- `new_map({ tile_w, tile_h, cols, rows, layers = { ... } })`: per-layer `parallax_x/y`, `scroll_vx/y`, `is_solid(wx, wy)`, and `draw(gfx, cam_x, cam_y)`.

## 7. Scene Manager (`acm.scene`)
Stack-based scenes (`go`, `push`, `pop`). `mgr.frame(raw_dt)` clamps `raw_dt` to `max_dt` (default `0.05s`) and runs up to `max_steps` (default `4`) fixed ticks (`1/60s`). Overlays draw from bottom to top while only the top scene receives `update` and input.

## 8. Persistence (`acm.save`)
Pure-Lua serialized table saved via `pyro.fs` (or `io` fallback). Uses temp-file write + rename for atomic updates. Corrupt or missing files fail open to defaults.
- `save.load()`, `save.submit_score(name, score, stage, date) -> is_ranked, rank`, `save.flush()`.

## 9. World Coordinator (`acm.world`)
`world:update(dt, rng)` runs in deterministic order:
1. Non-bullet entity kinematics, behaviors, and animation updates
2. Bullet pool update & bounds culling
3. Particles, map scrolling, and camera update
4. Collision resolution
5. Deferred pool `flush()`
