# ACM — Arcade Sprite Middleware for `pyro.game`

**ACM** is a pure-Lua (Lua 5.1 / LuaJIT) arcade middleware built on top of `pyro.game` — the arcade counterpart to `pyro-adventure` (ADM). Zero Pyro core changes, zero game-specific logic, and 100% headless-testable.

## Modules
| Module | Purpose |
|---|---|
| `modules/entity.lua` | Flat entity tables, kind-based preallocated pools (`pbullet=256`, `ebullet=1024`, `enemy=128`, `pickup=64`, `particle=512`), deferred kill flush, overflow policies, behavior registry |
| `modules/anim.lua` | Data-driven sprite sheet slicing (`tw/th/cols` or explicit rects) and animation FSM (`die > hit > move > idle`, `loop`/`once`/`pingpong`, `next`) |
| `modules/collision.lua` | `circle`, `aabb`, `circle↔aabb`, bitmask groups, uniform grid broadphase with direct fast-path (`<= 512` pairs), swept substep tunneling prevention |
| `modules/bullets.lua` | Bullet emitters (`aimed`, `fan`, `ring`, `spiral`, `wave`) + pool-backed update and bounds culling |
| `modules/particles.lua` | Ring-buffer particle emitter (velocity, gravity, drag, size/alpha fade, blend) |
| `modules/tilemap.lua` | Multi-layer parallax tilemap, solid tile lookup, camera (follow, clamp, shake, auto-scroll) |
| `modules/scene.lua` | Stack-based scene manager (`go`/`push`/`pop`) with fixed-timestep accumulator and `dt` clamp |
| `modules/save.lua` | Lightweight versioned persistence (highscores, settings, unlocks) via `pyro.fs` with atomic write & fail-open load |
| `modules/world.lua` | Coordinator joining pools, behaviors, anim, collision, bullets, particles, map, and camera |

## Install & Run
### As a Pyro Plugin
Place `pyro-acm` in your Pyro plugins directory (e.g. `~/.config/pyro/plugins/acm` or packaged `.pak`). Other game plugins can then load it via `require("acm")`.

### Quick Start
```lua
local acm = require("acm")
local game = acm.new({ w = 640, h = 480, scale = 2, fps = 60, backend = "gpu" })
-- Access subsystems: game.world, game.scenes, game.storage
-- World helpers: world:spawn/kill/flush/each/count/clear/clear_bullets/fire/emit/shake/update
```

See [MANUAL.md](MANUAL.md) for the full API reference.

## Tests (Headless)
```bash
luajit tests/run_all.lua
lua5.1 tests/run_all.lua
```

## License
Apache-2.0
