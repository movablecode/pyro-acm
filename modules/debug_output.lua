-- modules/debug_output.lua — Read-only "Debug Output" Workarea TUI tab for ACM
-- Opens a tab in the Pyro editor window (separate from the pyro.game window) showing:
--   * ACM lifecycle logs (version, options, pyro.game.start, close)
--   * Scene transitions and pcall-caught runtime errors (highlighted in red)
--   * Optional wrapped print(...) output (restored cleanly on close)
--   * Tail of Pyro's diagnostic file log (`pyro.log`) on Windows / Linux / macOS
--
-- Pure Lua 5.1 / LuaJIT. All Pyro calls are fail-open (pcall) so a TUI/fs error
-- never interrupts the game loop.

local M = {}

local DEFAULT_MAX_LINES = 500
local DEFAULT_TAIL_LINES = 20
local DEFAULT_TAIL_INTERVAL = 1.0 -- seconds between pyro.log polls
local TAIL_READ_BYTES = 16384

local LEVEL_ANSI = {
  err   = "\27[1;31m", -- bright red
  warn  = "\27[1;33m", -- yellow
  info  = "\27[36m",   -- cyan
  scene = "\27[32m",   -- green
  print = "\27[0m",    -- default
  log   = "\27[90m",   -- dim gray
}
local ANSI_RESET = "\27[0m"

local function trim_cr(s)
  return (tostring(s or ""):gsub("\r", ""))
end

local function split_lines(text)
  local out = {}
  if not text or text == "" then return out end
  local norm = text:gsub("\r\n", "\n"):gsub("\r", "\n")
  for line in (norm .. "\n"):gmatch("([^\n]*)\n") do
    out[#out + 1] = line
  end
  -- Drop trailing empty element created by a trailing newline
  if #out > 0 and out[#out] == "" then
    out[#out] = nil
  end
  return out
end

local function format_args(...)
  local n = select("#", ...)
  local parts = {}
  for i = 1, n do
    parts[i] = tostring(select(i, ...))
  end
  return table.concat(parts, "\t")
end

-- Returns candidate `pyro.log` paths for the current OS / environment.
function M.candidate_log_paths(env_fn)
  local get = env_fn or (os and os.getenv) or function() return nil end
  local paths = {}
  local seen = {}
  local function add(p)
    if p and p ~= "" and not seen[p] then
      seen[p] = true
      paths[#paths + 1] = p
    end
  end

  local local_app = get("LOCALAPPDATA")
  if local_app and local_app ~= "" then
    add(local_app .. "\\pyro\\pyro.log")
    add(local_app .. "/pyro/pyro.log")
  end

  local xdg_state = get("XDG_STATE_HOME")
  if xdg_state and xdg_state ~= "" then
    add(xdg_state .. "/pyro/pyro.log")
  end

  local home = get("HOME")
  if home and home ~= "" then
    add(home .. "/.local/state/pyro/pyro.log")
    add(home .. "/Library/Application Support/pyro/pyro.log")
  end

  return paths
end

-- Read the last `max_lines` lines from the first readable `pyro.log` candidate.
-- Returns `(lines_table, resolved_path)` or `(nil, nil)` when unavailable.
function M.read_pyro_log_tail(max_lines, explicit_path, env_fn)
  max_lines = max_lines or DEFAULT_TAIL_LINES
  local candidates = explicit_path and { explicit_path } or M.candidate_log_paths(env_fn)

  for _, path in ipairs(candidates) do
    local content = nil
    -- Prefer io.open with seek("end", -TAIL_READ_BYTES) so huge logs stay fast
    if io and type(io.open) == "function" then
      local ok, f = pcall(io.open, path, "rb")
      if ok and f then
        local ok_sz, sz = pcall(function() return f:seek("end") end)
        if ok_sz and type(sz) == "number" and sz > TAIL_READ_BYTES then
          pcall(function() f:seek("end", -TAIL_READ_BYTES) end)
        else
          pcall(function() f:seek("set", 0) end)
        end
        local ok_rd, data = pcall(function() return f:read("*a") end)
        pcall(function() f:close() end)
        if ok_rd and type(data) == "string" then
          content = data
        end
      end
    end

    -- Fallback: pyro.fs.read when io.open is unavailable or sandboxed
    if content == nil and pyro and pyro.fs and type(pyro.fs.read) == "function" then
      local ok, data = pcall(pyro.fs.read, path)
      if ok and type(data) == "string" then
        content = data
      end
    end

    if content ~= nil then
      local all = split_lines(content)
      local start_idx = math.max(1, #all - max_lines + 1)
      local tail = {}
      for i = start_idx, #all do
        tail[#tail + 1] = all[i]
      end
      return tail, path
    end
  end

  return nil, nil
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
  local tail_lines = opts.debug_output_tail_lines or opts.tail_lines or DEFAULT_TAIL_LINES
  local tail_interval = opts.debug_output_tail_interval or opts.tail_interval or DEFAULT_TAIL_INTERVAL
  local log_path_override = opts.debug_output_log_path or opts.log_path
  local title = opts.debug_output_title or "Debug Output"

  local dbg = {
    enabled = enabled,
    title = title,
    tab_id = nil,
    using_core_api = false,
    cols = opts.cols or 100,
    rows = opts.rows or 28,
    ring = make_ring(max_lines),
    tail_lines = tail_lines,
    tail_interval = tail_interval,
    tail_cache = {},
    tail_path = nil,
    tail_sig = nil,
    tail_elapsed = tail_interval, -- poll immediately on first tick/open
    dirty = false,
    flush_count = 0,
    last_err = nil,
    orig_print = nil,
    print_wrapped = false,
    closed = false,
  }

  local function timestamp()
    if os and type(os.date) == "function" then
      local ok, ts = pcall(os.date, "%H:%M:%S")
      if ok and ts then return ts end
    end
    return "00:00:00"
  end

  local function push_line(level, msg)
    local text = trim_cr(msg)
    local ts = timestamp()
    local split = split_lines(text)
    if #split == 0 then split = { "" } end
    local tag = level:upper()
    for _, line in ipairs(split) do
      ring_push(dbg.ring, {
        level = level,
        text = string.format("[%s] [%s] %s", ts, tag, line),
      })
    end
    dbg.dirty = true
  end

  local function emit_to_core(lvl, msg, allow_print_fallback)
    if pyro and pyro.debug_output and type(pyro.debug_output.log) == "function" then
      pcall(pyro.debug_output.log, lvl, msg)
      return true
    end
    if allow_print_fallback then
      local pfn = dbg.orig_print or _G.print
      if type(pfn) == "function" then
        pcall(pfn, string.format("[ACM][%s] %s", tostring(lvl):upper(), msg))
        return true
      end
    end
    return false
  end

  function dbg:log(level, ...)
    if not self.enabled then return end
    local lvl = level or "info"
    local msg = format_args(...)
    push_line(lvl, msg)
    if self.using_core_api then
      emit_to_core(lvl, msg, true)
    end
  end

  function dbg:info(...)  self:log("info", ...) end
  function dbg:warn(...)  self:log("warn", ...) end
  function dbg:scene(...) self:log("scene", ...) end

  function dbg:error(...)
    local msg = format_args(...)
    self:log("err", msg)
    if msg ~= self.last_err then
      self.last_err = msg
    end
  end

  -- Deduplicated error helper for 60 Hz frame callbacks.
  function dbg:error_once(msg)
    local s = tostring(msg)
    if s ~= self.last_err then
      self.last_err = s
      self:log("err", s)
      self:flush()
    end
  end

  function dbg:line_count()
    return self.ring.count
  end

  function dbg:lines()
    return ring_list(self.ring)
  end

  function dbg:refresh_tail(force)
    if not self.enabled then return false end
    if not force and self.tail_elapsed < self.tail_interval then
      return false
    end
    self.tail_elapsed = 0
    local tail, path = M.read_pyro_log_tail(self.tail_lines, log_path_override)
    local sig
    if tail then
      sig = (path or "") .. "\n" .. table.concat(tail, "\n")
    else
      sig = "__NONE__"
    end
    if sig ~= self.tail_sig then
      self.tail_sig = sig
      self.tail_path = path
      self.tail_cache = tail or {}
      self.dirty = true
      return true
    end
    return false
  end

  function dbg:render_ansi()
    local out = {}
    -- Clear screen + home cursor; ANSI terminals auto-fit latest rows at bottom.
    out[#out + 1] = "\27[2J\27[H"
    out[#out + 1] = LEVEL_ANSI.info .. "=== ACM " .. self.title .. " (read-only, auto-scroll) ===" .. ANSI_RESET

    local log_lines = ring_list(self.ring)
    local tail_header_lines = 1 + (self.tail_path and math.max(1, #self.tail_cache) or 1)
    local avail = math.max(4, (self.rows or 28) - 2 - tail_header_lines)
    local start_idx = math.max(1, #log_lines - avail + 1)

    for i = start_idx, #log_lines do
      local e = log_lines[i]
      local col = LEVEL_ANSI[e.level] or ANSI_RESET
      out[#out + 1] = col .. e.text .. ANSI_RESET
    end

    -- pyro.log tail section
    if self.tail_path then
      out[#out + 1] = LEVEL_ANSI.info .. "--- pyro.log tail (" .. self.tail_path .. ") ---" .. ANSI_RESET
      if #self.tail_cache == 0 then
        out[#out + 1] = LEVEL_ANSI.log .. "(empty)" .. ANSI_RESET
      else
        for _, line in ipairs(self.tail_cache) do
          out[#out + 1] = LEVEL_ANSI.log .. trim_cr(line) .. ANSI_RESET
        end
      end
    else
      out[#out + 1] = LEVEL_ANSI.log .. "--- pyro.log 없음 ---" .. ANSI_RESET
    end

    return table.concat(out, "\r\n")
  end

  function dbg:flush()
    if not self.enabled or not self.dirty then return false end
    if self.using_core_api then
      self.dirty = false
      return true
    end
    if not self.tab_id then return false end
    if not (pyro and pyro.term and type(pyro.term.write) == "function") then
      return false
    end
    local payload = self:render_ansi()
    local ok = pcall(pyro.term.write, self.tab_id, payload)
    if ok then
      self.dirty = false
      self.flush_count = self.flush_count + 1
      return true
    end
    return false
  end

  function dbg:tick(dt)
    if not self.enabled or self.closed then return false end
    self.tail_elapsed = self.tail_elapsed + (dt or 0)
    self:refresh_tail(false)
    if self.dirty then
      return self:flush()
    end
    return false
  end

  function dbg:wrap_print()
    if not self.enabled or self.print_wrapped then return false end
    if type(_G.print) ~= "function" then return false end
    self.orig_print = _G.print
    local orig = self.orig_print
    _G.print = function(...)
      local msg = format_args(...)
      push_line("print", msg)
      if self.using_core_api then
        -- When pyro.debug_output.log is missing, orig(...) already delivers the
        -- line to stdout/core tab, so pass allow_print_fallback=false here.
        emit_to_core("print", msg, false)
      end
      return orig(...)
    end
    self.print_wrapped = true
    return true
  end

  function dbg:unwrap_print()
    if not self.print_wrapped then return false end
    if self.orig_print then
      _G.print = self.orig_print
    end
    self.orig_print = nil
    self.print_wrapped = false
    return true
  end

  function dbg:open()
    if not self.enabled then return false end
    self.closed = false

    -- Pyro v0.9.12+: prefer native pyro.debug_output API to avoid duplicate tabs
    if pyro and pyro.debug_output and type(pyro.debug_output.open) == "function" then
      local ok = pcall(pyro.debug_output.open, { title = self.title })
      if ok then
        self.using_core_api = true
        self:refresh_tail(true)
        self.dirty = false
        return true
      end
    end

    -- Pyro v0.9.11: open a Workarea TUI tab directly
    if pyro and pyro.tui and type(pyro.tui.open) == "function" then
      local ok, tid = pcall(pyro.tui.open, {
        kind = "workarea",
        title = self.title,
        cols = self.cols,
        rows = self.rows,
        confirm_close = false,
        on_resize = function(_, cols, rows)
          if type(cols) == "number" and cols >= 10 then self.cols = cols end
          if type(rows) == "number" and rows >= 6 then self.rows = rows end
          self.dirty = true
          self:flush()
        end,
        on_close = function()
          self.tab_id = nil
          self:unwrap_print()
        end,
      })
      if ok and tid ~= nil then
        self.tab_id = tid
        self:refresh_tail(true)
        self.dirty = true
        self:flush()
        return true
      end
    end

    return false
  end

  function dbg:close()
    if self.closed then return end
    self.closed = true
    self:unwrap_print()
    if self.dirty then self:flush() end
  end

  return dbg
end

return M
