-- modules/tilemap.lua — Parallax multi-layer tilemap + camera (follow/clamp/shake/auto-scroll) + solid lookup
-- Lua 5.1 / LuaJIT compatible.

local M = {}

function M.new_camera(opts)
  opts = opts or {}
  local cam = {
    x = opts.x or 0,
    y = opts.y or 0,
    w = opts.w or 640,
    h = opts.h or 480,
    world_w = opts.world_w,
    world_h = opts.world_h,
    scroll_vx = opts.scroll_vx or 0,
    scroll_vy = opts.scroll_vy or 0,
    shake_mag = 0,
    shake_dur = 0,
    shake_t = 0,
    shake_ox = 0,
    shake_oy = 0,
    _target = nil,
  }

  function cam.follow(ent)
    cam._target = ent
  end

  function cam.shake(magnitude, duration)
    cam.shake_mag = math.max(cam.shake_mag, magnitude or 4)
    cam.shake_dur = math.max(cam.shake_dur, duration or 0.2)
    cam.shake_t = cam.shake_dur
  end

  function cam.clamp()
    if cam.world_w then
      local max_x = math.max(0, cam.world_w - cam.w)
      if cam.x < 0 then cam.x = 0 elseif cam.x > max_x then cam.x = max_x end
    end
    if cam.world_h then
      local max_y = math.max(0, cam.world_h - cam.h)
      if cam.y < 0 then cam.y = 0 elseif cam.y > max_y then cam.y = max_y end
    end
  end

  function cam.update(dt, rng)
    if cam._target then
      cam.x = (cam._target.x or 0) - cam.w * 0.5
      cam.y = (cam._target.y or 0) - cam.h * 0.5
    else
      cam.x = cam.x + cam.scroll_vx * dt
      cam.y = cam.y + cam.scroll_vy * dt
    end
    cam.clamp()

    if cam.shake_t > 0 then
      cam.shake_t = math.max(0, cam.shake_t - dt)
      local decay = cam.shake_dur > 0 and (cam.shake_t / cam.shake_dur) or 0
      local mag = cam.shake_mag * decay
      local r = rng or math.random
      cam.shake_ox = (r() * 2 - 1) * mag
      cam.shake_oy = (r() * 2 - 1) * mag
      if cam.shake_t == 0 then
        cam.shake_mag = 0
        cam.shake_dur = 0
        cam.shake_ox = 0
        cam.shake_oy = 0
      end
    end
  end

  function cam.render_pos()
    return cam.x + cam.shake_ox, cam.y + cam.shake_oy
  end

  return cam
end

function M.new_map(def)
  def = def or {}
  local map = {
    tile_w = def.tile_w or 16,
    tile_h = def.tile_h or 16,
    cols = def.cols or 0,
    rows = def.rows or 0,
    layers = {},
    solid_layer = def.solid_layer or "solid",
  }

  for _, l in ipairs(def.layers or {}) do
    map.layers[#map.layers + 1] = {
      name = l.name or "bg",
      tilemap_id = l.tilemap_id,
      data = l.data or {},
      parallax_x = l.parallax_x ~= nil and l.parallax_x or 1.0,
      parallax_y = l.parallax_y ~= nil and l.parallax_y or 1.0,
      offset_x = l.offset_x or 0,
      offset_y = l.offset_y or 0,
      alpha = l.alpha ~= nil and l.alpha or 1.0,
      scroll_vx = l.scroll_vx or 0,
      scroll_vy = l.scroll_vy or 0,
    }
  end

  function map.add_layer(l)
    map.layers[#map.layers + 1] = l
  end

  function map.get_layer(name)
    for _, l in ipairs(map.layers) do
      if l.name == name then return l end
    end
    return nil
  end

  function map.layer_camera(layer, cam_x, cam_y)
    return (cam_x or 0) * (layer.parallax_x or 1.0) + (layer.offset_x or 0),
           (cam_y or 0) * (layer.parallax_y or 1.0) + (layer.offset_y or 0)
  end

  function map.update(dt)
    for _, l in ipairs(map.layers) do
      if l.scroll_vx and l.scroll_vx ~= 0 then
        l.offset_x = (l.offset_x or 0) + l.scroll_vx * dt
      end
      if l.scroll_vy and l.scroll_vy ~= 0 then
        l.offset_y = (l.offset_y or 0) + l.scroll_vy * dt
      end
    end
  end

  function map.is_solid_tile(tx, ty)
    local layer = map.get_layer(map.solid_layer)
    if not layer or not layer.data then return false end
    if tx < 0 or ty < 0 or tx >= map.cols or ty >= map.rows then return false end
    local v = layer.data[ty * map.cols + tx + 1]
    return v ~= nil and v ~= 0
  end

  function map.is_solid(wx, wy)
    if map.tile_w <= 0 or map.tile_h <= 0 then return false end
    return map.is_solid_tile(math.floor(wx / map.tile_w), math.floor(wy / map.tile_h))
  end

  function map.draw(gfx, cam_x, cam_y)
    if not gfx or not gfx.tiles then return end
    for _, l in ipairs(map.layers) do
      if l.tilemap_id and l.data then
        local lx, ly = map.layer_camera(l, cam_x, cam_y)
        gfx.tiles(l.tilemap_id, l.data, math.floor(lx), math.floor(ly), l.alpha or 1.0)
      end
    end
  end

  return map
end

return M
