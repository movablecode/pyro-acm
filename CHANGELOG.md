# Changelog

## [0.1.5] - 2026-12-30
### Changed
- `init.lua`: log `"game closed"` via `pyro.debug_output.log("info", "game closed")` in `on_close`.
- `tests/run_all.lua`: verify `on_close` emits `("info", "game closed")` to `pyro.debug_output.log`.

## [0.1.4] - 2026-12-30
### Changed
- `modules/debug_output.lua`: removed the self-rendered Workarea TUI debug tab (`pyro.tui.open`, `pyro.term.write`, ANSI renderer, `_G.print` wrapper, `pyro.log` tail poller). Now uses **only** Pyro's core Debug Output API (`pyro.debug_output.open({ title = ... })` and `pyro.debug_output.log(level, msg)`), silently no-oping on older Pyro builds.
- `pyro-plugin.moon`: bumped `min_pyro` to `"0.9.13"` (first release with `pyro.debug_output.open({ title })` + `pyro.debug_output.log`).
- Normalized `"err"` → `"error"` and `"scene"` → `"info"` when forwarding to `pyro.debug_output.log`.

## [0.1.3] - 2026-12-30
### Fixed
- `modules/debug_output.lua`: in delegation mode (`pyro.debug_output` present), if `pyro.debug_output.log(level, msg)` is unavailable, `dbg:info`/`warn`/`error`/`scene`/`log` now fall back to printing `[ACM][LEVEL] msg` via the unwrapped `orig_print`/`_G.print` so logs still appear in the core Debug Output tab without recursing.
- `modules/debug_output.lua`: in delegation mode, the `_G.print` wrapper no longer calls `pyro.debug_output.log("print", ...)` before `orig(...)` so `print()` is not duplicated in Pyro v0.9.13+ `ConsoleLog`.
- `pyro.debug_output.open({ title = ... })` remains compatible whether the core API accepts or ignores the options table.

## [0.1.2] - 2026-12-30
### Added
- `modules/debug_output.lua`: read-only **"Debug Output"** Workarea TUI tab opened automatically in the Pyro editor window when `inst.run()` starts (`pyro.tui.open { kind = "workarea", title = "Debug Output" }` + `pyro.term.write`).
  - Logs ACM version, game options (`w/h/scale/fps/backend/title`), `pyro.game.start` call/return/errors, scene transitions, and `pcall`-caught runtime errors (highlighted in ANSI red with 60 Hz deduplication).
  - Ring buffer (default `500` lines), dirty-only redraw (zero overhead when unchanged), throttled `pyro.log` tail reader (Windows `%LOCALAPPDATA%`, Linux `$XDG_STATE_HOME` / `~/.local/state`, macOS `~/Library/Application Support`; prints `pyro.log 없음` if missing).
  - Optional `print(...)` capture restored cleanly on close.
  - Opt-out via `opts.debug_output = false` (enabled by default).
  - Delegates to `pyro.debug_output` automatically when running on Pyro v0.9.12+ to avoid duplicate tabs.
  - All TUI/fs calls fail open (`pcall`) so a missing API or read error never interrupts gameplay.
- `modules/scene.lua`: optional `on_transition(event, name, prev_name)` callback.
- `MANUAL.md`: documented the Debug Output tab options and `pyro.log` tail behavior.
- `tests/run_all.lua`: added unit tests covering ring buffer, dirty-only flush, `pyro.log` tail, `print` wrap/unwrap, Workarea TUI mock, `pyro.debug_output` delegation, and opt-out.

## [0.1.1] - 2026-12-29
### Added
- `modules/world.lua`: generic convenience delegates (`each`, `count`, `clear`, `clear_bullets`, `emit`, `shake`) for cleaner game code without bypassing pools/particles/camera.
- `modules/bullets.lua`: preserve optional `color` field on spawned bullet entities.
- `README.md` / `MANUAL.md`: added plugin install/run instructions and exact `world` / `particles` / `storage` API contract notes.
- `tests/run_all.lua`: added assertions covering the new `world` convenience delegates.

## [0.1.0] - 2026-12-29
### Added
- Initial `movablecode/pyro-acm` pure-Lua arcade middleware for `pyro.game`.
- `modules/entity.lua`: flat entity tables, kind-based pools (`pbullet=256`, `ebullet=1024`, `enemy=128`, `pickup=64`, `particle=512`), deferred kill flush, overflow policies, behavior registry.
- `modules/anim.lua`: data-driven sprite sheet slicing and `die > hit > move > idle` FSM.
- `modules/collision.lua`: `circle`/`aabb`/`circle↔aabb`, bitmask groups, uniform grid broadphase with direct fast-path, swept substep tunneling prevention.
- `modules/bullets.lua`: `aimed`/`fan`/`ring`/`spiral`/`wave` emitters and bounds culling.
- `modules/particles.lua`: ring-buffer particle emitter with gravity, drag, size/alpha fade, blend modes.
- `modules/tilemap.lua`: multi-layer parallax tilemap, solid lookup, camera follow/clamp/shake/auto-scroll.
- `modules/scene.lua`: stack-based scene manager and fixed-timestep accumulator with `dt` clamp.
- `modules/save.lua`: versioned score/highscore/settings persistence via `pyro.fs` with atomic write & fail-open load.
- `modules/world.lua`: integrated tick coordinator.
- `tests/run_all.lua`: headless LuaJIT unit test suite (including 1024-bullet stress check).
