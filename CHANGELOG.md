# Changelog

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
