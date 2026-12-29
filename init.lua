-- init.lua — ACM (Arcade Middleware) public facade for pyro.game (Lua 5.1 / LuaJIT)
-- Pure Lua middleware: zero game-specific code, zero pyro core changes.

local entity    = require("modules.entity")
local anim      = require("modules.anim")
local collision = require("modules.collision")
local bullets   = require("modules.bullets")
local particles = require("modules.particles")
local tilemap   = require("modules.tilemap")
local scene     = require("modules.scene")
local save      = require("modules.save")
local world     = require("modules.world")

local M = {
  VERSION   = "0.1.1",
  entity    = entity,
  anim      = anim,
  collision = collision,
  bullets   = bullets,
  particles = particles,
  tilemap   = tilemap,
  scene     = scene,
  save      = save,
  world     = world,
}

-- Convenience constructor creating a full headless-ready ACM instance.
function M.new(opts)
  opts = opts or {}
  local inst = {
    w = opts.w or 640,
    h = opts.h or 480,
    scale = opts.scale or 1,
    fps = opts.fps or 60,
    backend = opts.backend or "gpu",
    title = opts.title or "ACM Game",
    world = world.new(opts),
    scenes = scene.new_manager({
      fixed_dt = opts.fixed_dt or (1.0 / (opts.fps or 60)),
      max_dt = opts.max_dt or 0.05,
      max_steps = opts.max_steps or 4,
    }),
    storage = save.new(opts.save),
  }

  function inst.run()
    assert(pyro and pyro.game and type(pyro.game.start) == "function",
      "pyro.game.start is unavailable (use headless scenes.frame / world:update in tests)")
    return pyro.game.start({
      w = inst.w,
      h = inst.h,
      scale = inst.scale,
      fps = inst.fps,
      title = inst.title,
      backend = inst.backend,
      on_frame = function(dt)
        inst.scenes.frame(dt)
        inst.scenes.draw(pyro.game)
      end,
      on_key = function(...)
        inst.scenes.on_key(...)
      end,
      on_mouse = function(...)
        inst.scenes.on_mouse(...)
      end,
    })
  end

  return inst
end

return M
