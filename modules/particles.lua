-- modules/particles.lua — Ring-buffer particle emitter (velocity, gravity, drag, size/alpha fade, blend)
-- Lua 5.1 / LuaJIT compatible.

local M = {}

function M.new(opts)
  opts = opts or {}
  local cap = opts.max or 512
  local slots = {}
  for i = 1, cap do
    slots[i] = {
      active = false,
      x = 0, y = 0, vx = 0, vy = 0, gx = 0, gy = 0, drag = 0,
      life = 0, max_life = 1,
      size0 = 4, size1 = 0, size = 4,
      color = "#ffffff",
      alpha0 = 1.0, alpha1 = 0.0, alpha = 1.0,
      blend = "Alpha",
    }
  end

  local ps = {
    cap = cap,
    slots = slots,
    cursor = 1,
    active_count = 0,
    overflow_count = 0,
    presets = {},
  }

  function ps.define(name, spec)
    ps.presets[name] = spec
  end

  function ps.emit(spec_or_name, x, y, overrides)
    local spec = type(spec_or_name) == "string" and ps.presets[spec_or_name] or spec_or_name
    if not spec then return 0 end
    overrides = overrides or {}
    local count = overrides.count or spec.count or 8
    local spd_min = overrides.speed_min or spec.speed_min or 40
    local spd_max = overrides.speed_max or spec.speed_max or 120
    local ang_min = (overrides.angle_min or spec.angle_min or 0) * math.pi / 180
    local ang_max = (overrides.angle_max or spec.angle_max or 360) * math.pi / 180
    local life_min = overrides.life_min or spec.life_min or 0.25
    local life_max = overrides.life_max or spec.life_max or 0.6
    local gx = overrides.gx or spec.gx or 0
    local gy = overrides.gy or spec.gy or 0
    local drag = overrides.drag or spec.drag or 0
    local size0 = overrides.size0 or spec.size0 or 4
    local size1 = overrides.size1 or spec.size1 or 0
    local alpha0 = overrides.alpha0 or spec.alpha0 or 1.0
    local alpha1 = overrides.alpha1 or spec.alpha1 or 0.0
    local color = overrides.color or spec.color or "#ffffff"
    local blend = overrides.blend or spec.blend or "Alpha"
    local rng = overrides.rng or math.random

    local emitted = 0
    for _ = 1, count do
      local idx = ps.cursor
      ps.cursor = (ps.cursor % ps.cap) + 1
      local p = ps.slots[idx]
      if p.active then
        ps.overflow_count = ps.overflow_count + 1
      else
        ps.active_count = ps.active_count + 1
      end
      local t_ang = rng()
      local t_spd = rng()
      local t_life = rng()
      local ang = ang_min + (ang_max - ang_min) * t_ang
      local spd = spd_min + (spd_max - spd_min) * t_spd
      local ml = math.max(0.01, life_min + (life_max - life_min) * t_life)

      p.active = true
      p.x = x or 0
      p.y = y or 0
      p.vx = math.cos(ang) * spd
      p.vy = math.sin(ang) * spd
      p.gx = gx
      p.gy = gy
      p.drag = drag
      p.life = ml
      p.max_life = ml
      p.size0 = size0
      p.size1 = size1
      p.size = size0
      p.alpha0 = alpha0
      p.alpha1 = alpha1
      p.alpha = alpha0
      p.color = color
      p.blend = blend
      emitted = emitted + 1
    end
    return emitted
  end

  function ps.update(dt)
    for i = 1, ps.cap do
      local p = ps.slots[i]
      if p.active then
        p.life = p.life - dt
        if p.life <= 0 then
          p.active = false
          ps.active_count = ps.active_count - 1
        else
          p.vx = p.vx + p.gx * dt
          p.vy = p.vy + p.gy * dt
          if p.drag > 0 then
            local damp = math.max(0, 1 - p.drag * dt)
            p.vx = p.vx * damp
            p.vy = p.vy * damp
          end
          p.x = p.x + p.vx * dt
          p.y = p.y + p.vy * dt
          local u = 1.0 - (p.life / p.max_life)
          p.size = p.size0 + (p.size1 - p.size0) * u
          p.alpha = p.alpha0 + (p.alpha1 - p.alpha0) * u
        end
      end
    end
  end

  function ps.each(fn)
    for i = 1, ps.cap do
      local p = ps.slots[i]
      if p.active then fn(p) end
    end
  end

  function ps.clear()
    for i = 1, ps.cap do
      ps.slots[i].active = false
    end
    ps.active_count = 0
    ps.cursor = 1
  end

  function ps.draw(gfx, cam_x, cam_y)
    if not gfx then return end
    cam_x = cam_x or 0
    cam_y = cam_y or 0
    for i = 1, ps.cap do
      local p = ps.slots[i]
      if p.active and p.alpha > 0 and p.size > 0 then
        if gfx.blend then gfx.blend(p.blend) end
        if gfx.alpha then gfx.alpha(p.alpha) end
        if gfx.fill_circle then
          gfx.fill_circle(p.x - cam_x, p.y - cam_y, p.size, p.color)
        elseif gfx.rect then
          local s = p.size * 2
          gfx.rect(p.x - cam_x - p.size, p.y - cam_y - p.size, s, s, p.color, true)
        end
      end
    end
    if gfx.alpha then gfx.alpha(1.0) end
    if gfx.blend then gfx.blend("Alpha") end
  end

  return ps
end

return M
