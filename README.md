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

### Quick Start (Danmaku Skeleton, v0.1.1 API)
```lua
local acm = require("acm")

local game = acm.new({
  w = 640, h = 480, scale = 2, fps = 60, backend = "gpu",
  title = "Danmaku Demo",
  pools = { pbullet = 256, ebullet = 1024, enemy = 64, particle = 512 },
  save = { path = "highscore.lua", max_scores = 10 },
})

local world = game.world
world.particles.define("spark", { count = 6, speed_min = 40, speed_max = 120, life_min = 0.15, life_max = 0.35 })

local stage = {}
function stage:enter()
  world:clear()
  self.player = world:spawn("player", { x = 320, y = 410, r = 4, hp = 3, invuln = 0 })
  self.boss = world:spawn("enemy", { x = 320, y = 100, r = 24, hp = 200 })
  self.fire_cd, self.emitter = 0, {}

  world.collide.on("pbullet", "enemy", function(b, e)
    e.hp = e.hp - (b.dmg or 1)
    world:kill(b)
    world:emit("spark", b.x, b.y)
    if e.hp <= 0 then
      world:kill(e)
      world:clear_bullets("enemy")
      world:shake(6, 0.3)
      game.storage.submit_score("PILOT", 1000, "stage1")
      game.storage.flush()
    end
  end)

  world.collide.on("ebullet", "player", function(b, p)
    world:kill(b)
    if p.invuln <= 0 then
      p.hp = p.hp - 1
      p.invuln = 1.5
      world:shake(4, 0.2)
    end
  end)
end

function stage:update(dt)
  self.fire_cd = self.fire_cd - dt
  if self.fire_cd <= 0 and self.boss and self.boss.alive then
    self.fire_cd = 0.35
    world:fire({
      kind = "ebullet", pattern = "spiral",
      x = self.boss.x, y = self.boss.y,
      count = 12, speed = 150, phase_step_deg = 15,
      r = 4, color = 0xFFFF6B6B,
    }, self.emitter)
  end
  world:update(dt)
end

function stage:draw(gfx)
  world:each("enemy", function(e) gfx.fill_circle(e.x, e.y, e.col_r, "#ff4d6d") end)
  world:each("ebullet", function(b) gfx.fill_circle(b.x, b.y, b.col_r, "#ff9f1c") end)
  world.particles.draw(gfx)
  if self.player then gfx.fill_circle(self.player.x, self.player.y, 4, "#8ecae6") end
end

game.scenes.register("stage1", stage)
game.scenes.go("stage1")
game.run()
```

See [MANUAL.md](MANUAL.md) for the full API reference.

## Limitations / Roadmap
- **Pure-Lua hot path:** Bullet pools and collision run in LuaJIT. Very high density (`2,000+` active bullets with per-frame software rendering) may eventually benefit from an optional Rust batch-draw/collision fast path in `pyro.game`.
- **No built-in SFX rate-limiting:** Rapid multi-hit/explosion frames can saturate `pyro.sound` channels; games should add per-SFX cooldowns (a shared `acm.audio` helper is planned).
- **No input action abstraction / gamepad support:** Games currently bind `on_key` / `on_mouse` directly; a unified action map (`move_x`, `move_y`, `fire`, `focus`, `bomb`) is on the roadmap.
- **No fixed-point deterministic replay:** `scene` uses fixed `1/60s` steps with `dt` clamp and `world:update(dt, rng?)` accepts a custom RNG, but full input-replay verification is not included yet.
- **No visual authoring tool yet:** Data tables are edited by hand (`ARCEX` editor analogous to `ADMEX` is out of scope for v0.1).
- **Particles stored outside `world.pools`:** Use `world.particles.each(fn)` / `world.particles.draw(gfx)` rather than `world:each("particle", fn)`.

## Tests (Headless)
```bash
luajit tests/run_all.lua
lua5.1 tests/run_all.lua
```

## License
Apache-2.0

## Robust Code
ACM follows Pyro's **`docs/PYRO_ROBUSTNESS.md`** reliability principles (fail-open optional features, configurable limits, boundary validation, errors as data, bounded loops). See **`docs/ACM_ROBUSTNESS.md`** and the **Robust Code Checklist & Audit** section in `MANUAL.md`.
