-- modules/collision.lua — Circle / AABB / Circle-AABB, bitmask groups, uniform grid broadphase with fast-path, swept substep
-- Lua 5.1 / LuaJIT compatible (no bit32 dependency issues: pure Lua power-of-2 mask helper).

local M = {}

M.GROUPS = {
  player  = 1,
  enemy   = 2,
  pbullet = 4,
  ebullet = 8,
  pickup  = 16,
  solid   = 32,
}

M.FAST_PATH_PAIR_LIMIT = 512

-- Pure-Lua bitwise AND for non-negative integers up to 2^31 (Lua 5.1 / LuaJIT portable).
local function band(a, b)
  local res, p = 0, 1
  while a > 0 and b > 0 do
    local ra, rb = a % 2, b % 2
    if ra == 1 and rb == 1 then res = res + p end
    a = (a - ra) / 2
    b = (b - rb) / 2
    p = p * 2
  end
  return res
end

function M.circle_vs_circle(ax, ay, ar, bx, by, br)
  local dx = ax - bx
  local dy = ay - by
  local r = ar + br
  return (dx * dx + dy * dy) <= (r * r)
end

function M.aabb_vs_aabb(ax, ay, aw, ah, bx, by, bw, bh)
  local ahw, ahh = aw * 0.5, ah * 0.5
  local bhw, bhh = bw * 0.5, bh * 0.5
  return math.abs(ax - bx) <= (ahw + bhw) and math.abs(ay - by) <= (ahh + bhh)
end

function M.circle_vs_aabb(cx, cy, cr, bx, by, bw, bh)
  local hw, hh = bw * 0.5, bh * 0.5
  local nx = cx
  if nx < bx - hw then nx = bx - hw elseif nx > bx + hw then nx = bx + hw end
  local ny = cy
  if ny < by - hh then ny = by - hh elseif ny > by + hh then ny = by + hh end
  local dx = cx - nx
  local dy = cy - ny
  return (dx * dx + dy * dy) <= (cr * cr)
end

local function check_pair_at(a, ax, ay, b, bx, by)
  local sa = a.col_shape or "circle"
  local sb = b.col_shape or "circle"
  if sa == "circle" and sb == "circle" then
    return M.circle_vs_circle(ax, ay, a.col_r or 0, bx, by, b.col_r or 0)
  elseif sa == "aabb" and sb == "aabb" then
    return M.aabb_vs_aabb(ax, ay, a.col_w or 0, a.col_h or 0, bx, by, b.col_w or 0, b.col_h or 0)
  elseif sa == "circle" and sb == "aabb" then
    return M.circle_vs_aabb(ax, ay, a.col_r or 0, bx, by, b.col_w or 0, b.col_h or 0)
  else
    return M.circle_vs_aabb(bx, by, b.col_r or 0, ax, ay, a.col_w or 0, a.col_h or 0)
  end
end

-- Check entity A vs entity B with optional swept substep to prevent high-speed tunneling.
function M.overlap(a, b, substeps)
  local ox_a, oy_a = a.col_ox or 0, a.col_oy or 0
  local ox_b, oy_b = b.col_ox or 0, b.col_oy or 0
  local ax1, ay1 = a.x + ox_a, a.y + oy_a
  local bx1, by1 = b.x + ox_b, b.y + oy_b

  if check_pair_at(a, ax1, ay1, b, bx1, by1) then
    return true
  end

  local steps = substeps or 1
  if steps <= 1 then
    -- Auto-detect tunneling risk for fast circles
    local ax0, ay0 = (a.prev_x or a.x) + ox_a, (a.prev_y or a.y) + oy_a
    local dx, dy = ax1 - ax0, ay1 - ay0
    local min_r = math.max(1, math.min(a.col_r or 1, b.col_r or 1))
    local dist_sq = dx * dx + dy * dy
    if dist_sq > (min_r * min_r * 4) then
      steps = math.min(16, math.max(3, math.ceil(math.sqrt(dist_sq) / min_r)))
    else
      return false
    end
  end

  local ax0, ay0 = (a.prev_x or a.x) + ox_a, (a.prev_y or a.y) + oy_a
  local bx0, by0 = (b.prev_x or b.x) + ox_b, (b.prev_y or b.y) + oy_b
  for s = 1, steps - 1 do
    local t = s / steps
    local ax = ax0 + (ax1 - ax0) * t
    local ay = ay0 + (ay1 - ay0) * t
    local bx = bx0 + (bx1 - bx0) * t
    local by = by0 + (by1 - by0) * t
    if check_pair_at(a, ax, ay, b, bx, by) then
      return true
    end
  end
  return false
end

function M.group_bit(name)
  if type(name) == "number" then return name end
  return M.GROUPS[name] or 0
end

function M.mask_allows(a, b)
  if not a.col_mask and not b.col_mask then return true end
  local ga = M.group_bit(a.col_group or a.kind)
  local gb = M.group_bit(b.col_group or b.kind)
  if a.col_mask and band(a.col_mask, gb) == 0 then return false end
  if b.col_mask and band(b.col_mask, ga) == 0 then return false end
  return true
end

function M.new(opts)
  opts = opts or {}
  local col = {
    cell_size = opts.cell_size or 64,
    fast_path_limit = opts.fast_path_limit or M.FAST_PATH_PAIR_LIMIT,
    handlers = {},
    _grid = {},
    _used_keys = {},
    _seen = {},
    last_mode = "idle",
    last_checks = 0,
    last_hits = 0,
  }

  function col.on(kind_a, kind_b, fn)
    assert(type(fn) == "function", "collision handler must be a function")
    col.handlers[#col.handlers + 1] = { a = kind_a, b = kind_b, fn = fn }
  end

  local function cell_key(cx, cy)
    return (cx + 32768) * 65536 + (cy + 32768)
  end

  local function entity_extents(e)
    if e.col_shape == "aabb" then
      return (e.col_w or 0) * 0.5, (e.col_h or 0) * 0.5
    end
    local r = e.col_r or 0
    return r, r
  end

  local function clear_grid()
    for i = 1, #col._used_keys do
      local k = col._used_keys[i]
      local bucket = col._grid[k]
      if bucket then
        for j = 1, #bucket do bucket[j] = nil end
      end
      col._used_keys[i] = nil
    end
  end

  local function insert_grid(e)
    local cs = col.cell_size
    local hw, hh = entity_extents(e)
    local cx = e.x + (e.col_ox or 0)
    local cy = e.y + (e.col_oy or 0)
    local x0 = math.floor((cx - hw) / cs)
    local x1 = math.floor((cx + hw) / cs)
    local y0 = math.floor((cy - hh) / cs)
    local y1 = math.floor((cy + hh) / cs)
    for gx = x0, x1 do
      for gy = y0, y1 do
        local k = cell_key(gx, gy)
        local bucket = col._grid[k]
        if not bucket then
          bucket = {}
          col._grid[k] = bucket
        end
        if #bucket == 0 then
          col._used_keys[#col._used_keys + 1] = k
        end
        bucket[#bucket + 1] = e
      end
    end
  end

  local function run_pair(pools, rule)
    local pa = pools:get_pool(rule.a)
    local pb = pools:get_pool(rule.b)
    local na, nb = pa.count, pb.count
    if na == 0 or nb == 0 then return end

    local total_pairs = na * nb
    if total_pairs <= col.fast_path_limit then
      col.last_mode = "direct"
      for i = 1, na do
        local ea = pa.slots[pa.active[i]]
        if ea and ea.active and ea.alive then
          for j = 1, nb do
            local eb = pb.slots[pb.active[j]]
            if eb and eb.active and eb.alive and ea.id ~= eb.id then
              col.last_checks = col.last_checks + 1
              if M.mask_allows(ea, eb) and M.overlap(ea, eb) then
                col.last_hits = col.last_hits + 1
                rule.fn(ea, eb, pools)
                if not ea.alive then break end
              end
            end
          end
        end
      end
      return
    end

    -- Uniform grid broadphase
    col.last_mode = "grid"
    clear_grid()
    for j = 1, nb do
      local eb = pb.slots[pb.active[j]]
      if eb and eb.active and eb.alive then
        insert_grid(eb)
      end
    end

    local cs = col.cell_size
    local seen = col._seen
    for i = 1, na do
      local ea = pa.slots[pa.active[i]]
      if ea and ea.active and ea.alive then
        local hw, hh = entity_extents(ea)
        local cx = ea.x + (ea.col_ox or 0)
        local cy = ea.y + (ea.col_oy or 0)
        local x0 = math.floor((cx - hw) / cs)
        local x1 = math.floor((cx + hw) / cs)
        local y0 = math.floor((cy - hh) / cs)
        local y1 = math.floor((cy + hh) / cs)
        for gx = x0, x1 do
          for gy = y0, y1 do
            local bucket = col._grid[cell_key(gx, gy)]
            if bucket then
              for k = 1, #bucket do
                local eb = bucket[k]
                if eb and eb.active and eb.alive and ea.id ~= eb.id and seen[eb.id] ~= i then
                  seen[eb.id] = i
                  col.last_checks = col.last_checks + 1
                  if M.mask_allows(ea, eb) and M.overlap(ea, eb) then
                    col.last_hits = col.last_hits + 1
                    rule.fn(ea, eb, pools)
                    if not ea.alive then break end
                  end
                end
              end
            end
            if not ea.alive then break end
          end
          if not ea.alive then break end
        end
      end
    end
    for k in pairs(seen) do seen[k] = nil end
  end

  function col.resolve(pools)
    col.last_checks = 0
    col.last_hits = 0
    col.last_mode = "idle"
    for i = 1, #col.handlers do
      run_pair(pools, col.handlers[i])
    end
  end

  return col
end

return M
