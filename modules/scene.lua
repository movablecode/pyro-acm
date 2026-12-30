-- modules/scene.lua — Stack-based scene manager & fixed-timestep accumulator with dt clamp
-- Lua 5.1 / LuaJIT compatible.

local M = {}

function M.new_manager(opts)
  opts = opts or {}
  local mgr = {
    registry = {},
    stack = {},
    fixed_dt = opts.fixed_dt or (1.0 / 60.0),
    max_dt = opts.max_dt or 0.05,
    max_steps = opts.max_steps or 4,
    accum = 0,
    steps_last = 0,
    on_transition = opts.on_transition,
  }

  function mgr.register(name, scene)
    assert(type(name) == "string" and name ~= "", "scene name must be a non-empty string")
    assert(type(scene) == "table", "scene must be a table")
    mgr.registry[name] = scene
  end

  function mgr.current()
    return mgr.stack[#mgr.stack]
  end

  function mgr.current_name()
    local top = mgr.stack[#mgr.stack]
    return top and top._name or nil
  end

  function mgr.depth()
    return #mgr.stack
  end

  function mgr.go(name, ctx)
    local next_s = assert(mgr.registry[name], "unknown scene: " .. tostring(name))
    local prev_name = mgr.current_name()
    for i = #mgr.stack, 1, -1 do
      local old = mgr.stack[i]
      if old.exit then old:exit() end
      mgr.stack[i] = nil
    end
    next_s._name = name
    mgr.stack[1] = next_s
    mgr.accum = 0
    if mgr.on_transition then pcall(mgr.on_transition, "go", name, prev_name) end
    if next_s.enter then next_s:enter(ctx) end
    return next_s
  end

  function mgr.push(name, ctx)
    local next_s = assert(mgr.registry[name], "unknown scene: " .. tostring(name))
    local prev = mgr.stack[#mgr.stack]
    local prev_name = prev and prev._name or nil
    if prev and prev.pause then prev:pause() end
    next_s._name = name
    mgr.stack[#mgr.stack + 1] = next_s
    if mgr.on_transition then pcall(mgr.on_transition, "push", name, prev_name) end
    if next_s.enter then next_s:enter(ctx) end
    return next_s
  end

  function mgr.pop()
    if #mgr.stack == 0 then return nil end
    local old = mgr.stack[#mgr.stack]
    local old_name = old and old._name or nil
    mgr.stack[#mgr.stack] = nil
    if old.exit then old:exit() end
    local top = mgr.stack[#mgr.stack]
    local top_name = top and top._name or nil
    if mgr.on_transition then pcall(mgr.on_transition, "pop", top_name, old_name) end
    if top and top.resume then top:resume() end
    return old
  end

  function mgr.frame(raw_dt)
    local dt = math.max(0, math.min(raw_dt or 0, mgr.max_dt))
    mgr.accum = mgr.accum + dt
    local steps = 0
    local top = mgr.stack[#mgr.stack]
    while mgr.accum >= mgr.fixed_dt and steps < mgr.max_steps do
      mgr.accum = mgr.accum - mgr.fixed_dt
      steps = steps + 1
      if top and top.update then
        top:update(mgr.fixed_dt)
        -- Refresh top in case update switched/pushed/popped a scene.
        top = mgr.stack[#mgr.stack]
      end
    end
    mgr.steps_last = steps
    return steps
  end

  function mgr.draw(...)
    -- Draw from bottom of stack upward so overlays (e.g. pause) render over stage.
    for i = 1, #mgr.stack do
      local s = mgr.stack[i]
      if s.draw then s:draw(...) end
    end
  end

  function mgr.on_key(...)
    local top = mgr.stack[#mgr.stack]
    if top and top.on_key then return top:on_key(...) end
  end

  function mgr.on_mouse(...)
    local top = mgr.stack[#mgr.stack]
    if top and top.on_mouse then return top:on_mouse(...) end
  end

  return mgr
end

return M
