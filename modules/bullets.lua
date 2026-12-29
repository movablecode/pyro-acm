-- modules/bullets.lua — Pattern emitters (aimed/fan/ring/spiral/wave) & bullet update/cull
-- Lua 5.1 / LuaJIT compatible. Uses entity pools directly (no duplicate pool implementation).

local M = {}

local function deg2rad(d)
  return d * math.pi / 180.0
end

local function spawn_one(pools, kind, x, y, angle_rad, speed, spec)
  local def = {
    x = x,
    y = y,
    vx = math.cos(angle_rad) * speed,
    vy = math.sin(angle_rad) * speed,
    ax = spec.ax or 0,
    ay = spec.ay or 0,
    rot = angle_rad,
    spin = spec.spin or 0,
    r = spec.r or 4,
    dmg = spec.dmg or 1,
    ttl = spec.ttl or 10,
    sprite_id = spec.sprite_id,
    color = spec.color,
    layer = spec.layer or 30,
    tag = spec.tag,
    blend = spec.blend,
    alpha = spec.alpha or 1.0,
    data = spec.wave_amp and {
      wave_amp = spec.wave_amp,
      wave_freq = spec.wave_freq or 6,
      base_angle = angle_rad,
      speed = speed,
    } or nil,
  }
  return pools:spawn(kind, def)
end

-- Fire a bullet pattern.
-- spec = {
--   kind = "ebullet"|"pbullet",
--   pattern = "aimed"|"fan"|"ring"|"spiral"|"wave",
--   x, y, target_x, target_y,
--   angle_deg, count, spread_deg, speed, spin, accel, ttl, r, dmg, sprite_id,
--   wave_amp, wave_freq,
-- }
function M.fire(pools, spec, emitter_state)
  local kind = spec.kind or "ebullet"
  local pattern = spec.pattern or "aimed"
  local x, y = spec.x or 0, spec.y or 0
  local speed = spec.speed or 160
  local count = math.max(1, spec.count or 1)
  local spawned = 0

  local base_angle
  if spec.angle_deg ~= nil then
    base_angle = deg2rad(spec.angle_deg)
  elseif spec.target_x ~= nil and spec.target_y ~= nil then
    base_angle = math.atan2(spec.target_y - y, spec.target_x - x)
  else
    base_angle = math.pi * 0.5 -- default downward
  end

  if pattern == "aimed" then
    if spawn_one(pools, kind, x, y, base_angle, speed, spec) then
      spawned = spawned + 1
    end
  elseif pattern == "fan" then
    local spread = deg2rad(spec.spread_deg or 45)
    if count == 1 then
      if spawn_one(pools, kind, x, y, base_angle, speed, spec) then spawned = spawned + 1 end
    else
      local start_a = base_angle - spread * 0.5
      local step = spread / (count - 1)
      for i = 0, count - 1 do
        if spawn_one(pools, kind, x, y, start_a + step * i, speed, spec) then
          spawned = spawned + 1
        end
      end
    end
  elseif pattern == "ring" then
    local step = (math.pi * 2) / count
    for i = 0, count - 1 do
      if spawn_one(pools, kind, x, y, base_angle + step * i, speed, spec) then
        spawned = spawned + 1
      end
    end
  elseif pattern == "spiral" then
    local phase = 0
    if emitter_state then
      phase = emitter_state._spiral_phase or 0
      emitter_state._spiral_phase = phase + deg2rad(spec.phase_step_deg or 18)
    end
    local step = (math.pi * 2) / count
    for i = 0, count - 1 do
      if spawn_one(pools, kind, x, y, base_angle + phase + step * i, speed, spec) then
        spawned = spawned + 1
      end
    end
  elseif pattern == "wave" then
    local wspec = {
      ax = spec.ax, ay = spec.ay, spin = spec.spin, r = spec.r, dmg = spec.dmg,
      ttl = spec.ttl, sprite_id = spec.sprite_id, layer = spec.layer, tag = spec.tag,
      blend = spec.blend, alpha = spec.alpha,
      wave_amp = spec.wave_amp or 80,
      wave_freq = spec.wave_freq or 6,
    }
    local spread = deg2rad(spec.spread_deg or 0)
    local start_a = count == 1 and base_angle or (base_angle - spread * 0.5)
    local step = count == 1 and 0 or (spread / (count - 1))
    for i = 0, count - 1 do
      if spawn_one(pools, kind, x, y, start_a + step * i, speed, wspec) then
        spawned = spawned + 1
      end
    end
  end
  return spawned
end

-- Update all bullets in `kind` pool (kinematics, wave sway, ttl, bounds culling).
function M.update(pools, kind, dt, bounds_w, bounds_h, margin)
  margin = margin or 32
  local min_x, max_x = -margin, (bounds_w or 640) + margin
  local min_y, max_y = -margin, (bounds_h or 480) + margin
  pools:each(kind, function(b)
    b.prev_x = b.x
    b.prev_y = b.y
    b.age = b.age + dt
    if b.ttl and b.age >= b.ttl then
      pools:kill(b)
      return
    end
    if b.data and b.data.wave_amp then
      local ba = b.data.base_angle
      local spd = b.data.speed
      local lateral = math.cos(b.age * b.data.wave_freq) * b.data.wave_amp
      local nx, ny = -math.sin(ba), math.cos(ba)
      b.vx = math.cos(ba) * spd + nx * lateral
      b.vy = math.sin(ba) * spd + ny * lateral
    else
      b.vx = b.vx + (b.ax or 0) * dt
      b.vy = b.vy + (b.ay or 0) * dt
    end
    b.x = b.x + b.vx * dt
    b.y = b.y + b.vy * dt
    if b.spin and b.spin ~= 0 then
      b.rot = b.rot + b.spin * dt
    end
    if b.x < min_x or b.x > max_x or b.y < min_y or b.y > max_y then
      pools:kill(b)
    end
  end)
end

return M
