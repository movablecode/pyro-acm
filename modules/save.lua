-- modules/save.lua — Lightweight versioned score/highscore/settings persistence (fail-open + atomic write)
-- Pure Lua serializer (no external JSON dependency). Supports injectable `fs` adapter for headless tests.

local M = {}

M.VERSION = 1

local function default_data()
  return {
    version = M.VERSION,
    highscores = {},
    settings = { sfx_vol = 1.0, bgm_vol = 1.0 },
    unlocks = {},
  }
end

local function escape_str(s)
  s = tostring(s)
  s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r")
  return '"' .. s .. '"'
end

local function serialize_value(v)
  local t = type(v)
  if t == "number" or t == "boolean" then
    return tostring(v)
  elseif t == "string" then
    return escape_str(v)
  elseif t == "table" then
    local is_array = true
    local n = 0
    for k, _ in pairs(v) do
      if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
        is_array = false
        break
      end
      if k > n then n = k end
    end
    local parts = {}
    if is_array and n > 0 then
      for i = 1, n do parts[i] = serialize_value(v[i]) end
      return "{" .. table.concat(parts, ",") .. "}"
    else
      for k, val in pairs(v) do
        local key
        if type(k) == "string" and k:match("^[%a_][%w_]*$") then
          key = k
        else
          key = "[" .. serialize_value(k) .. "]"
        end
        parts[#parts + 1] = key .. "=" .. serialize_value(val)
      end
      return "{" .. table.concat(parts, ",") .. "}"
    end
  end
  return "nil"
end

local function deserialize_safe(src)
  if type(src) ~= "string" or src == "" then return nil end
  local chunk = "return " .. src
  local fn
  if setfenv then
    fn = loadstring(chunk)
    if not fn then return nil end
    setfenv(fn, {})
  else
    fn = load(chunk, "acm_save", "t", {})
    if not fn then return nil end
  end
  local ok, val = pcall(fn)
  if ok and type(val) == "table" then return val end
  return nil
end

function M.new(opts)
  opts = opts or {}
  local path = opts.path or "acm_save.lua"
  local max_scores = opts.max_scores or 10
  local fs = opts.fs or (pyro and pyro.fs) or nil

  local store = {
    path = path,
    max_scores = max_scores,
    data = default_data(),
    last_error = nil,
  }

  local function read_file(p)
    if fs and type(fs.read) == "function" then
      local ok, content = pcall(fs.read, p)
      if ok and type(content) == "string" then return content end
      return nil
    end
    local f = io.open(p, "r")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
  end

  local function write_atomic(p, content)
    local tmp = p .. ".tmp"
    if fs and type(fs.write) == "function" then
      local ok, err = pcall(fs.write, tmp, content)
      if not ok then return false, tostring(err) end
      if type(fs.rename) == "function" then
        local ok_r, err_r = pcall(fs.rename, tmp, p)
        if ok_r then return true, nil end
        -- Fallback if rename not supported in mock/fs
        local ok_w, err_w = pcall(fs.write, p, content)
        return ok_w, ok_w and nil or tostring(err_w or err_r)
      end
      local ok_w, err_w = pcall(fs.write, p, content)
      return ok_w, ok_w and nil or tostring(err_w)
    end
    local f, err = io.open(tmp, "w")
    if not f then return false, tostring(err) end
    f:write(content)
    f:close()
    local ok_r, err_r = os.rename(tmp, p)
    if not ok_r then
      os.remove(tmp)
      return false, tostring(err_r)
    end
    return true, nil
  end

  function store.load()
    local raw = read_file(store.path)
    if not raw then
      store.data = default_data()
      return store.data, nil
    end
    local parsed = deserialize_safe(raw)
    if not parsed then
      store.last_error = "corrupt save file; reset to defaults"
      store.data = default_data()
      return store.data, store.last_error
    end
    if type(parsed.highscores) ~= "table" then parsed.highscores = {} end
    if type(parsed.settings) ~= "table" then parsed.settings = default_data().settings end
    if type(parsed.unlocks) ~= "table" then parsed.unlocks = {} end
    parsed.version = parsed.version or M.VERSION
    store.data = parsed
    return store.data, nil
  end

  function store.flush()
    local payload = serialize_value(store.data)
    local ok, err = write_atomic(store.path, payload)
    if not ok then store.last_error = err end
    return ok, err
  end

  function store.submit_score(name, score, stage, date)
    score = tonumber(score) or 0
    local entry = {
      name = tostring(name or "AAA"),
      score = score,
      stage = stage or 1,
      date = date or "",
    }
    local list = store.data.highscores
    list[#list + 1] = entry
    table.sort(list, function(a, b) return (a.score or 0) > (b.score or 0) end)
    while #list > store.max_scores do
      list[#list] = nil
    end
    local rank = nil
    for i = 1, #list do
      if list[i] == entry then
        rank = i
        break
      end
    end
    return rank ~= nil, rank
  end

  function store.highscores()
    return store.data.highscores
  end

  return store
end

return M
