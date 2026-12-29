-- modules/entity.lua — Flat entity tables, kind-based preallocated pools, deferred flush, behavior registry
-- Lua 5.1 / LuaJIT compatible. Zero game-specific logic.

local M = {}

M.DEFAULT_CAPACITIES = {
  player   = 4,
  enemy    = 128,
  pbullet  = 256,
  ebullet  = 1024,
  pickup   = 64,
  particle = 512,
  fx       = 64,
}

-- Overflow policy per kind: "drop_new" | "overwrite_oldest" | "warn_drop"
M.DEFAULT_OVERFLOW = {
  player   = "warn_drop",
  enemy    = "warn_drop",
  pbullet  = "drop_new",
  ebullet  = "drop_new",
  pickup   = "overwrite_oldest",
  particle = "overwrite_oldest",
  fx       = "overwrite_oldest",
}

local function reset_slot(e, id, kind)
  e.id = id
  e.active = false
  e.alive = false
  e.kind = kind
  e.tag = nil
  e.layer = 20
  e.x = 0
  e.y = 0
  e.prev_x = 0
  e.prev_y = 0
  e.vx = 0
  e.vy = 0
  e.ax = 0
  e.ay = 0
  e.rot = 0
  e.spin = 0
  e.sx = 1
  e.sy = 1
  e.hp = 1
  e.max_hp = 1
  e.dmg = 1
  e.invuln = 0
  e.age = 0
  e.ttl = nil
  e.sprite_id = nil
  e.anim = nil
  e.anim_state = "idle"
  e.anim_frame = 1
  e.anim_t = 0
  e.anim_dir = 1
  e.anim_done = false
  e.hit_timer = 0
  e.blend = nil
  e.alpha = 1.0
  e.flip_x = false
  e.flip_y = false
  e.col_shape = "circle"
  e.col_r = 6
  e.col_w = 0
  e.col_h = 0
  e.col_ox = 0
  e.col_oy = 0
  e.col_group = kind
  e.col_mask = nil
  e.behaviors = nil
  e.data = nil
  e._spawn_seq = 0
  return e
end

local function apply_def(e, def)
  if not def then return end
  for k, v in pairs(def) do
    if k == "col" and type(v) == "table" then
      e.col_shape = v.shape or e.col_shape
      e.col_r     = v.r or e.col_r
      e.col_w     = v.w or e.col_w
      e.col_h     = v.h or e.col_h
      e.col_ox    = v.ox or 0
      e.col_oy    = v.oy or 0
      e.col_group = v.group or e.col_group
      e.col_mask  = v.mask or e.col_mask
    elseif k == "id" or k == "active" or k == "alive" or k == "_spawn_seq" then
      -- Pool-managed fields cannot be overridden by callers.
    else
      e[k] = v
    end
  end
  if def.max_hp == nil and def.hp ~= nil then
    e.max_hp = def.hp
  end
  if def.r ~= nil then e.col_r = def.r end
  if def.w ~= nil then e.col_w = def.w end
  if def.h ~= nil then e.col_h = def.h end
  e.prev_x = e.x
  e.prev_y = e.y
end

-- Behavior registry (stateless update functions)
function M.new_behavior_registry()
  local reg = { _map = {} }
  function reg.register(name, fn)
    assert(type(name) == "string" and name ~= "", "behavior name must be a non-empty string")
    assert(type(fn) == "function", "behavior handler must be a function")
    reg._map[name] = fn
  end
  function reg.get(name)
    return reg._map[name]
  end
  return reg
end

-- Pool container for all entity kinds
function M.new_pools(capacities, overflow_policies)
  local caps = {}
  for k, v in pairs(M.DEFAULT_CAPACITIES) do caps[k] = v end
  if capacities then
    for k, v in pairs(capacities) do caps[k] = v end
  end

  local policies = {}
  for k, v in pairs(M.DEFAULT_OVERFLOW) do policies[k] = v end
  if overflow_policies then
    for k, v in pairs(overflow_policies) do policies[k] = v end
  end

  local pools = {
    _by_kind = {},
    _next_id = 1,
    _spawn_seq = 1,
    _pending_kill = {},
    _pending_count = 0,
    dropped = {},
    warned = {},
  }

  local function ensure_kind(kind)
    local p = pools._by_kind[kind]
    if p then return p end
    local cap = caps[kind] or 64
    local slots = {}
    local free = {}
    for i = 1, cap do
      slots[i] = reset_slot({}, 0, kind)
      free[i] = cap - i + 1
    end
    p = {
      kind = kind,
      cap = cap,
      policy = policies[kind] or "drop_new",
      slots = slots,
      free = free,
      free_top = cap,
      active = {},       -- dense list of active slot indices
      active_pos = {},   -- slot_index -> position in active list
      cursor = 1,        -- ring cursor for overwrite_oldest
      count = 0,
    }
    pools._by_kind[kind] = p
    pools.dropped[kind] = 0
    pools.warned[kind] = 0
    return p
  end

  for k, _ in pairs(caps) do ensure_kind(k) end

  function pools:get_pool(kind)
    return ensure_kind(kind)
  end

  function pools:spawn(kind, def)
    local p = ensure_kind(kind)
    local slot_idx
    local reused_active = false

    if p.free_top > 0 then
      slot_idx = p.free[p.free_top]
      p.free[p.free_top] = nil
      p.free_top = p.free_top - 1
    else
      if p.policy == "overwrite_oldest" and p.cap > 0 then
        -- Find lowest _spawn_seq active slot
        local best_idx, best_seq = nil, math.huge
        for i = 1, p.count do
          local si = p.active[i]
          local s = p.slots[si]
          if s._spawn_seq < best_seq then
            best_seq = s._spawn_seq
            best_idx = si
          end
        end
        slot_idx = best_idx or p.cursor
        p.cursor = (p.cursor % p.cap) + 1
        reused_active = true
        pools.dropped[kind] = (pools.dropped[kind] or 0) + 1
      else
        pools.dropped[kind] = (pools.dropped[kind] or 0) + 1
        if p.policy == "warn_drop" then
          pools.warned[kind] = (pools.warned[kind] or 0) + 1
        end
        return nil, "pool_full"
      end
    end

    local e = p.slots[slot_idx]
    local id = self._next_id
    self._next_id = id + 1
    local seq = self._spawn_seq
    self._spawn_seq = seq + 1

    reset_slot(e, id, kind)
    e.active = true
    e.alive = true
    e._spawn_seq = seq
    e._slot = slot_idx
    apply_def(e, def)

    if not reused_active then
      p.count = p.count + 1
      p.active[p.count] = slot_idx
      p.active_pos[slot_idx] = p.count
    end
    return e, nil
  end

  function pools:kill(ent)
    if not ent or not ent.active or not ent.alive then return false end
    ent.alive = false
    self._pending_count = self._pending_count + 1
    self._pending_kill[self._pending_count] = ent
    return true
  end

  function pools:flush()
    local flushed = 0
    for i = 1, self._pending_count do
      local e = self._pending_kill[i]
      self._pending_kill[i] = nil
      if e and e.active and not e.alive then
        local p = self._by_kind[e.kind]
        if p then
          local slot_idx = e._slot
          local pos = p.active_pos[slot_idx]
          if pos then
            local last_idx = p.active[p.count]
            p.active[pos] = last_idx
            p.active_pos[last_idx] = pos
            p.active[p.count] = nil
            p.active_pos[slot_idx] = nil
            p.count = p.count - 1
          end
          e.active = false
          p.free_top = p.free_top + 1
          p.free[p.free_top] = slot_idx
          flushed = flushed + 1
        end
      end
    end
    self._pending_count = 0
    return flushed
  end

  function pools:clear(kind)
    local function clear_one(p)
      for i = 1, p.count do
        local si = p.active[i]
        local e = p.slots[si]
        e.active = false
        e.alive = false
        p.active[i] = nil
        p.active_pos[si] = nil
        p.free_top = p.free_top + 1
        p.free[p.free_top] = si
      end
      p.count = 0
    end
    if kind then
      local p = self._by_kind[kind]
      if p then clear_one(p) end
    else
      for _, p in pairs(self._by_kind) do clear_one(p) end
      for i = 1, self._pending_count do self._pending_kill[i] = nil end
      self._pending_count = 0
    end
  end

  function pools:count(kind)
    if kind then
      local p = self._by_kind[kind]
      return p and p.count or 0
    end
    local total = 0
    for _, p in pairs(self._by_kind) do total = total + p.count end
    return total
  end

  function pools:each(kind, fn)
    local p = self._by_kind[kind]
    if not p then return end
    for i = 1, p.count do
      local e = p.slots[p.active[i]]
      if e and e.active and e.alive then
        fn(e, i)
      end
    end
  end

  function pools:each_all(fn)
    for _, p in pairs(self._by_kind) do
      for i = 1, p.count do
        local e = p.slots[p.active[i]]
        if e and e.active and e.alive then
          fn(e)
        end
      end
    end
  end

  function pools:stats()
    local out = {}
    for k, p in pairs(self._by_kind) do
      out[k] = {
        active = p.count,
        cap = p.cap,
        free = p.free_top,
        dropped = self.dropped[k] or 0,
        warned = self.warned[k] or 0,
        policy = p.policy,
      }
    end
    return out
  end

  return pools
end

return M
