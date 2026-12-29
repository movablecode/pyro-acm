-- modules/world.lua — Lightweight coordinator joining pools, behaviors, anim, collision, bullets, particles, camera, map
-- Lua 5.1 / LuaJIT compatible.

local entity_mod = require("modules.entity")
local anim_mod = require("modules.anim")
local collision_mod = require("modules.collision")
local bullets_mod = require("modules.bullets")
local particles_mod = require("modules.particles")
local tilemap_mod = require("modules.tilemap")

local M = {}

function M.new(opts)
  opts = opts or {}
  local w = opts.w or 640
  local h = opts.h or 480

  local world = {
    w = w,
    h = h,
    pools = entity_mod.new_pools(opts.pools, opts.overflow),
    behaviors = entity_mod.new_behavior_registry(),
    anim = anim_mod.new(),
    collide = collision_mod.new(opts.collision),
    particles = particles_mod.new({ max = (opts.pools and opts.pools.particle) or 512 }),
    camera = tilemap_mod.new_camera({ w = w, h = h, world_w = opts.world_w, world_h = opts.world_h }),
    map = nil,
    score = 0,
  }

  function world:spawn(kind, def)
    return self.pools:spawn(kind, def)
  end

  function world:kill(ent)
    return self.pools:kill(ent)
  end

  function world:flush()
    return self.pools:flush()
  end

  function world:fire(spec, emitter_state)
    return bullets_mod.fire(self.pools, spec, emitter_state)
  end

  function world:update(dt, rng)
    -- 1. Advance non-bullet entities & run registered behaviors
    self.pools:each_all(function(e)
      if e.kind == "pbullet" or e.kind == "ebullet" then return end
      e.prev_x = e.x
      e.prev_y = e.y
      e.age = e.age + dt
      if e.invuln and e.invuln > 0 then e.invuln = math.max(0, e.invuln - dt) end
      if e.ttl and e.age >= e.ttl then
        self.pools:kill(e)
        return
      end
      e.vx = e.vx + (e.ax or 0) * dt
      e.vy = e.vy + (e.ay or 0) * dt
      e.x = e.x + e.vx * dt
      e.y = e.y + e.vy * dt
      if e.spin and e.spin ~= 0 then e.rot = e.rot + e.spin * dt end
      if e.behaviors then
        for i = 1, #e.behaviors do
          local b = e.behaviors[i]
          local fn = type(b) == "function" and b or self.behaviors.get(b)
          if fn then fn(e, dt, self) end
        end
      end
      self.anim.update(e, dt)
    end)

    -- 2. Advance bullets (specialized kernel, bounds cull)
    bullets_mod.update(self.pools, "pbullet", dt, self.w, self.h)
    bullets_mod.update(self.pools, "ebullet", dt, self.w, self.h)

    -- 3. Particles, map scroll, camera
    self.particles.update(dt)
    if self.map then self.map.update(dt) end
    self.camera.update(dt, rng)

    -- 4. Resolve collisions
    self.collide.resolve(self.pools)

    -- 5. Deferred pool return
    self.pools:flush()
  end

  return world
end

return M
