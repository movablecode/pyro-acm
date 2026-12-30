-- modules/debug_output.lua — Thin fail-open wrapper over Pyro's core Debug Output tab
-- Uses ONLY `pyro.debug_output.open({ title = ... })` and `pyro.debug_output.log(level, msg)`
-- (Pyro v0.9.13+). Silently no-ops on older Pyro builds or headless runs.
--
-- Pure Lua 5.1 / LuaJIT. All Pyro calls are guarded with pcall so logging never
-- interrupts the game loop.

local M = {}

local DEFAULT_MAX_LINES = 500

local CORE_LEVEL_MAP = {
  info  = "info",
  warn  = "warn",
  err   = "error",
  error = "error",
  print = "print",
  scene = "info",
}

local function format_args(...)
  local n = select("#", ...)
  local parts = {}
  for i = 1, n do
    parts[i] = tostring(select(i, ...))
  end
  return table.concat(parts, "\t")
end

local function make_ring(max_lines)
  return {
    max_lines = math.max(10, max_lines or DEFAULT_MAX_LINES),
    lines = {},
    head = 1,
    count = 0,
  }
end

local function ring_push(ring, entry)
  if ring.count < ring.max_lines then
    ring.count = ring.count + 1
    ring.lines[ring.count] = entry
  else
    ring.lines[ring.head] = entry
    ring.head = (ring.head % ring.max_lines) + 1
  end
end

local function ring_list(ring)
  local out = {}
  if ring.count < ring.max_lines then
    for i = 1, ring.count do out[i] = ring.lines[i] end
  else
    for i = 0, ring.max_lines - 1 do
      local idx = ((ring.head - 1 + i) % ring.max_lines) + 1
      out[i + 1] = ring.lines[idx]
    end
  end
  return out
end

function M.new(opts)
  opts = opts or {}
  local enabled = (opts.debug_output ~= false)
  local max_lines = opts.debug_output_max_lines or opts.max_lines or DEFAULT_MAX_LINES
  local title = opts.debug_output_title or "Debug Output"

  local dbg = {
    enabled = enabled,
    title = title,
    core_open = false,
    ring = make_ring(max_lines),
    last_err = nil,
    closed = false,
  }

  local function timestamp()
    if os and type(os.date) == "function" then
      local ok, ts = pcall(os.date, "%H:%M:%S")
      if ok and ts then return ts end
    end
    return "00:00:00"
  end

  local function emit_core(level, msg)
    if pyro and pyro.debug_output and type(pyro.debug_output.log) == "function" then
      local core_lvl = CORE_LEVEL_MAP[tostring(level or "info"):lower()] or "info"
      pcall(pyro.debug_output.log, core_lvl, msg)
      return true
    end
    return false
  end

  function dbg:log(level, ...)
    if not self.enabled then return end
    local lvl = tostring(level or "info"):lower()
    local msg = format_args(...)
    ring_push(self.ring, {
      level = lvl,
      text = string.format("[%s] [%s] %s", timestamp(), lvl:upper(), msg),
    })
    emit_core(lvl, msg)
  end

  function dbg:info(...)  self:log("info", ...) end
  function dbg:warn(...)  self:log("warn", ...) end
  function dbg:scene(...) self:log("scene", ...) end

  function dbg:error(...)
    local msg = format_args(...)
    self:log("error", msg)
    if msg ~= self.last_err then
      self.last_err = msg
    end
  end

  -- Deduplicated error helper for 60 Hz frame callbacks.
  function dbg:error_once(msg)
    local s = tostring(msg)
    if s ~= self.last_err then
      self.last_err = s
      self:log("error", s)
    end
  end

  function dbg:line_count()
    return self.ring.count
  end

  function dbg:lines()
    return ring_list(self.ring)
  end

  function dbg:open()
    if not self.enabled then return false end
    self.closed = false
    if pyro and pyro.debug_output and type(pyro.debug_output.open) == "function" then
      local ok, res = pcall(pyro.debug_output.open, { title = self.title })
      if ok and res ~= false then
        self.core_open = true
        return true
      end
    end
    return false
  end

  -- Retained as lightweight no-ops for API compatibility with ACM v0.1.2/v0.1.3 callers.
  function dbg:flush() return false end
  function dbg:tick() return false end

  function dbg:close()
    self.closed = true
    self.core_open = false
  end

  return dbg
end

return M
