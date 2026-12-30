# ACM Manual (v0.1.1)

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
Convenience methods on `world`:
- `world:spawn(kind, def)`, `world:kill(ent)`, `world:flush()`
- `world:each(kind, fn)`, `world:count(kind)`, `world:clear(kind?)` (clears `particles` when `kind` is `nil` or `"particle"`)
- `world:clear_bullets(team_or_kind?, on_clear?)` (`"enemy"` → `"ebullet"`, `"player"` → `"pbullet"`)
- `world:fire(spec, emitter_state?)` (supports optional `color`, `angle_deg`, `phase_step_deg`, `spin`)
- `world:emit(spec_or_name, x, y, overrides?)`, `world:shake(magnitude, duration)`

`world:update(dt, rng?)` runs in deterministic order:
1. Non-bullet entity kinematics, behaviors, and animation updates
2. Bullet pool update & bounds culling (uses `world.w`, `world.h`)
3. Particles, map scrolling, and camera update (`rng` is optional PRNG function)
4. Collision resolution
5. Deferred pool `flush()`

> Note: Particles live in the dedicated ring buffer `world.particles` (`world.particles.each(fn)` / `world.particles.draw(gfx)`), not inside `world.pools`. Persistence is exposed on `game.storage` (`save.load()`, `save.submit_score(...)`, `save.flush()`).

## 10. Minimal Working Example (v0.1.1)
Avoid draft names from early design notes (`arc.*`, `game.save`, `game.new_world`, `world:update(dt, bounds)`). Use the exact v0.1.1 contract:
- `game = acm.new({ w, h, scale, fps, backend, pools, save })` → `game.world`, `game.scenes`, `game.storage`, `game.run()`
- `world:fire({ kind = "ebullet", pattern = "aimed"|"fan"|"ring"|"spiral"|"wave", angle_deg, phase_step_deg, spin, color, ... }, emitter_state?)`
- `world:update(dt, rng?)` (bounds come from `world.w`, `world.h`; 2nd argument is an optional PRNG function, not a bounds table)
- `world.particles.each(fn)` / `world.particles.draw(gfx)` for particle rendering
- `game.storage.load()` / `game.storage.submit_score(name, score, stage, date)` / `game.storage.flush()`

```lua
local acm = require("acm")
local game = acm.new({ w = 640, h = 480, pools = { ebullet = 1024 } })
local w = game.world
local boss = w:spawn("enemy", { x = 320, y = 100, r = 20, hp = 50 })
w:fire({ kind = "ebullet", pattern = "ring", x = boss.x, y = boss.y, count = 16, speed = 120, color = 0xFFFF6B6B })
w:update(1 / 60)
assert(w:count("ebullet") == 16)
```


## Debug Output Tab (`v0.1.2`)

Starting with `v0.1.2`, `inst.run()` automatically opens a read-only **"Debug Output"** Workarea TUI tab in the Pyro editor window (separate from the `pyro.game` window). It works out of the box on **Pyro v0.9.11** via `pyro.tui.open { kind = "workarea", ... }` + `pyro.term.write`, and automatically delegates to `pyro.debug_output` on **Pyro v0.9.12+** to avoid duplicate tabs.

In delegation mode (`v0.1.3+`), `pyro.debug_output.open({ title = ... })` is called (safe whether the core accepts or ignores `opts`). Structured ACM logs (`info`/`warn`/`error`/`scene`) route to `pyro.debug_output.log(level, msg)` when available, or fall back to `[ACM][LEVEL] msg` via `print()` (using the unwrapped original `print` to prevent recursion).

### What it displays
- **ACM lifecycle logs:** ACM version, game options (`title`, `w`, `h`, `scale`, `fps`, `backend`), `pyro.game.start` call/return/error, and window close.
- **Scene transitions:** `go` / `push` / `pop` events via `scene.on_transition`.
- **Errors:** `pcall`-caught errors from `on_frame`, `on_key`, and `on_mouse`, highlighted in ANSI red (`on_frame` errors are deduplicated so 60 Hz loops never spam).
- **`print(...)` capture:** Wrapped during `inst.run()` and cleanly restored when the game closes or the tab is closed.
- **`pyro.log` tail:** Polls Pyro's diagnostic log once per second (last `16 KB` read, showing the last `20` lines):
  - Windows: `%LOCALAPPDATA%\pyro\pyro.log`
  - Linux: `$XDG_STATE_HOME/pyro/pyro.log` or `~/.local/state/pyro/pyro.log`
  - macOS: `~/Library/Application Support/pyro/pyro.log`
  - If unreadable/missing, displays `--- pyro.log 없음 ---`.

### Options (`acm.new(opts)`)
| Option | Default | Description |
|---|---:|---|
| `debug_output` | `true` | Set `false` to disable the tab and `print` capture completely |
| `debug_output_title` | `"Debug Output"` | Tab title |
| `debug_output_max_lines` | `500` | Ring-buffer line cap |
| `debug_output_tail_lines` | `20` | Number of `pyro.log` tail lines shown |
| `debug_output_tail_interval` | `1.0` | Seconds between `pyro.log` polls |
| `debug_output_log_path` | auto | Explicit override path for `pyro.log` |

All TUI and filesystem calls are fail-open (`pcall`): if `pyro.tui.open`, `pyro.term.write`, or reading `pyro.log` fails, the game keeps running normally. Redraws are dirty-only (zero overhead when nothing changed).


## Robust Code Checklist & Audit

ACM follows Pyro's cross-system **`docs/PYRO_ROBUSTNESS.md`** principles (full doc: **`docs/ACM_ROBUSTNESS.md`**): *no hardcoded limit, validation check, or environment difference should crash or freeze the game.*

### Checklist (for ACM & games built on ACM)
- [ ] **Fail-open optional features:** Wrap `pyro.tui`, `pyro.fs`, `pyro.sound`/`pyro.music`, and `io.open` calls in `pcall`.
- [ ] **No hardcoded hardware/content limits:** Expose capacities/thresholds via `opts` with safe defaults (never assume a fixed screen/GPU/audio limit).
- [ ] **Validate & clamp at one boundary:** Clamp `dt`, coordinates, color values, and pool sizes once at entry.
- [ ] **Errors are data:** Prefer returning `false, err` over `error()`/`assert()` during live play; log to Debug Output (`dbg:error_once`).
- [ ] **Avoid runtime `assert`/`error`:** Restrict `assert()` to explicit developer setup/registration errors.
- [ ] **Bounded loops & fixed-size buffers:** Cap accumulator steps (`max_steps`), particle/log ring buffers, and pool sizes (`drop_new` / `overwrite_oldest`).

### Code Audit Findings (v0.1.3) & Suggested Fixes
| File:Line | Finding | Severity | Suggested Fix |
|---|---|---|---|
| `init.lua:59` | `assert(pyro and pyro.game ...)` throws inside `inst.run()`. | Low | Return `false, "pyro.game.start unavailable"` (or keep `assert` documented as caller contract). |
| `init.lua:115` | `error(ret, 0)` re-throws `pyro.game.start` error after logging it. | Medium | Consider returning `false, ret` so host launchers can display the error gracefully. |
| `modules/save.lua:95,117` | `io.open` calls are not wrapped in `pcall` (sandboxed/read-only fs). | Low | Wrap `io.open`/`write`/`close` in `pcall` and return `nil, err` consistently. |
| `modules/scene.lua:39,55` | `assert(mgr.registry[name], "unknown scene: ...")` crashes on typo/missing scene during gameplay. | Medium | Return `nil, "unknown scene: ..."` and log via `on_transition`/Debug Output instead of crashing the frame loop. |
| `modules/anim.lua:22-27,51-52` | Setup `assert()` calls (acceptable at load time, risky if data-pack driven). | Low | Optionally validate via a pack-load helper returning `false, err`. |
| `modules/collision.lua:20`, `scene.lua:84`, `save.lua:167`, `anim.lua:124` | All 4 `while` loops are **strictly bounded** (halves ints, `max_steps=4`, pops tail, `step_dt > 0`). | OK | Keep current guards; add unit test if `step_dt` calculation changes. |
| `modules/entity.lua:6-12`, `collision.lua:15`, `debug_output.lua:13-16` | Default capacities (`pbullet=256`, `ebullet=1024`, `particle=512`, `FAST_PATH_PAIR_LIMIT=512`, `DEFAULT_MAX_LINES=500`, `TAIL_READ_BYTES=16384`). | OK | Already overridable via `opts` (except `TAIL_READ_BYTES` — consider exposing if needed). |
