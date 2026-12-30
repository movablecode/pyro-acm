-- init.lua — ACM (Arcade Middleware) public facade for pyro.game (Lua 5.1 / LuaJIT)
-- Pure Lua middleware: zero game-specific code, zero pyro core changes.

local entity    = require("modules.entity")
local anim      = require("modules.anim")
local collision = require("modules.collision")
local bullets   = require("modules.bullets")
local particles = require("modules.particles")
local tilemap   = require("modules.tilemap")
local scene        = require("modules.scene")
local save         = require("modules.save")
local world        = require("modules.world")
local debug_output = require("modules.debug_output")

local M = {
  VERSION      = "0.1.3",
  entity       = entity,
  anim         = anim,
  collision    = collision,
  bullets      = bullets,
  particles    = particles,
  tilemap      = tilemap,
  scene        = scene,
  save         = save,
  world        = world,
  debug_output = debug_output,
}

-- Convenience constructor creating a full headless-ready ACM instance.
function M.new(opts)
  opts = opts or {}
  local dbg = debug_output.new(opts)
  local scenes = scene.new_manager({
    fixed_dt = opts.fixed_dt or (1.0 / (opts.fps or 60)),
    max_dt = opts.max_dt or 0.05,
    max_steps = opts.max_steps or 4,
    on_transition = function(ev, name, prev_name)
      if prev_name then
        dbg:scene(string.format("%s: %s -> %s", ev, tostring(prev_name), tostring(name)))
      else
        dbg:scene(string.format("%s: %s", ev, tostring(name)))
      end
    end,
  })
  local inst = {
    w = opts.w or 640,
    h = opts.h or 480,
    scale = opts.scale or 1,
    fps = opts.fps or 60,
    backend = opts.backend or "gpu",
    title = opts.title or "ACM Game",
    world = world.new(opts),
    scenes = scenes,
    storage = save.new(opts.save),
    debug_output = dbg,
  }

  function inst.run()
    assert(pyro and pyro.game and type(pyro.game.start) == "function",
      "pyro.game.start is unavailable (use headless scenes.frame / world:update in tests)")

    -- Open read-only "Debug Output" Workarea TUI tab (fail-open, disabled via opts.debug_output = false)
    if dbg.enabled then
      dbg:open()
      dbg:wrap_print()
      dbg:info(string.format(
        "ACM v%s starting: title=%q %dx%d scale=%s fps=%s backend=%s",
        M.VERSION, tostring(inst.title), inst.w, inst.h,
        tostring(inst.scale), tostring(inst.fps), tostring(inst.backend)
      ))
      dbg:info("calling pyro.game.start(...)")
      dbg:flush()
    end

    local ok, ret = pcall(pyro.game.start, {
      w = inst.w,
      h = inst.h,
      scale = inst.scale,
      fps = inst.fps,
      title = inst.title,
      backend = inst.backend,
      on_frame = function(dt)
        local ok_f, err_f = pcall(function()
          inst.scenes.frame(dt)
          inst.scenes.draw(pyro.game)
        end)
        if not ok_f then
          dbg:error_once("on_frame: " .. tostring(err_f))
        end
        dbg:tick(dt)
      end,
      on_key = function(...)
        local ok_k, err_k = pcall(inst.scenes.on_key, ...)
        if not ok_k then
          dbg:error("on_key: " .. tostring(err_k))
          dbg:flush()
        end
      end,
      on_mouse = function(...)
        local ok_m, err_m = pcall(inst.scenes.on_mouse, ...)
        if not ok_m then
          dbg:error("on_mouse: " .. tostring(err_m))
          dbg:flush()
        end
      end,
      on_close = function()
        dbg:info("game window closed")
        dbg:close()
      end,
    })

    if not ok then
      dbg:error("pyro.game.start error: " .. tostring(ret))
      dbg:flush()
      error(ret, 0)
    end
    dbg:info("pyro.game.start returned: " .. tostring(ret))
    dbg:flush()
    return ret
  end

  return inst
end

return M
