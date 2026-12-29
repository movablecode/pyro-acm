-- modules/anim.lua — Data-driven sprite sheet slicing & animation FSM (die > hit > move > idle)
-- Lua 5.1 / LuaJIT compatible.

local M = {}

M.STATE_PRIORITY = {
  idle = 10,
  move = 20,
  hit  = 30,
  die  = 40,
}

function M.new()
  local anim = {
    sheets = {},
    sets = {},
  }

  -- Define a sprite sheet layout (grid or explicit frame rectangles).
  -- spec = { tw, th, cols, rows, pivot_x, pivot_y, frames = { {x,y,w,h}, ... } }
  function anim.define_sheet(id, spec)
    assert(type(id) == "string" and id ~= "", "sheet id must be a non-empty string")
    assert(type(spec) == "table", "sheet spec must be a table")
    local frames = spec.frames
    if not frames then
      local tw = assert(spec.tw, "sheet.tw required when frames omitted")
      local th = assert(spec.th, "sheet.th required when frames omitted")
      local cols = spec.cols or 1
      local rows = spec.rows or 1
      frames = {}
      local idx = 1
      for r = 0, rows - 1 do
        for c = 0, cols - 1 do
          frames[idx] = { x = c * tw, y = r * th, w = tw, h = th }
          idx = idx + 1
        end
      end
    end
    anim.sheets[id] = {
      id = id,
      frames = frames,
      pivot_x = spec.pivot_x or 0.5,
      pivot_y = spec.pivot_y or 0.5,
    }
    return anim.sheets[id]
  end

  -- Define named animation clips for a set/character id.
  -- clips = { idle = { frames={1,2}, fps=8, loop="loop" }, hit = { frames={3}, fps=12, loop="once", next="idle" }, ... }
  function anim.define(set_id, clips)
    assert(type(set_id) == "string" and set_id ~= "", "anim set_id must be a non-empty string")
    assert(type(clips) == "table", "anim clips must be a table")
    local normalized = {}
    for state, def in pairs(clips) do
      local frames = def.frames or { 1 }
      normalized[state] = {
        frames = frames,
        fps = def.fps or 8,
        loop = def.loop or "loop", -- "loop" | "once" | "pingpong"
        next = def.next,
        priority = def.priority or M.STATE_PRIORITY[state] or 15,
      }
    end
    anim.sets[set_id] = normalized
    return normalized
  end

  function anim.get_frame_rect(sheet_id, frame_idx)
    local sheet = anim.sheets[sheet_id]
    if not sheet then return nil end
    return sheet.frames[frame_idx]
  end

  function anim.set_state(ent, state, force)
    local set_id = ent.anim or ent.sprite_id
    local set = set_id and anim.sets[set_id]
    if not set then return false end
    local target = set[state]
    if not target then return false end

    local cur_state = ent.anim_state
    if not force then
      if cur_state == state then
        return false
      end
      local cur = set[cur_state]
      -- Respect priority lock: die cannot be interrupted; hit resists move/idle while playing.
      if cur_state == "die" then
        return false
      end
      if cur and not ent.anim_done and cur.priority > target.priority then
        return false
      end
    end

    ent.anim_state = state
    ent.anim_frame = 1
    ent.anim_t = 0
    ent.anim_dir = 1
    ent.anim_done = false
    return true
  end

  function anim.update(ent, dt)
    local set_id = ent.anim or ent.sprite_id
    local set = set_id and anim.sets[set_id]
    if not set then return end
    local clip = set[ent.anim_state]
    if not clip then return end
    local n = #clip.frames
    if n <= 1 or clip.fps <= 0 then
      ent.anim_frame = 1
      if clip.loop == "once" then
        ent.anim_done = true
        if clip.next and set[clip.next] then
          anim.set_state(ent, clip.next, true)
        end
      end
      return
    end

    local step_dt = 1.0 / clip.fps
    ent.anim_t = (ent.anim_t or 0) + dt
    while ent.anim_t >= step_dt do
      ent.anim_t = ent.anim_t - step_dt
      if clip.loop == "loop" then
        ent.anim_frame = (ent.anim_frame % n) + 1
      elseif clip.loop == "once" then
        if ent.anim_frame < n then
          ent.anim_frame = ent.anim_frame + 1
        else
          ent.anim_done = true
          if clip.next and set[clip.next] then
            anim.set_state(ent, clip.next, true)
          end
          break
        end
      elseif clip.loop == "pingpong" then
        local dir = ent.anim_dir or 1
        local nxt = ent.anim_frame + dir
        if nxt > n then
          dir = -1
          nxt = math.max(1, n - 1)
        elseif nxt < 1 then
          dir = 1
          nxt = math.min(n, 2)
        end
        ent.anim_dir = dir
        ent.anim_frame = nxt
      end
    end
  end

  function anim.current_sheet_frame(ent)
    local set_id = ent.anim or ent.sprite_id
    local set = set_id and anim.sets[set_id]
    if not set then return 1 end
    local clip = set[ent.anim_state]
    if not clip then return 1 end
    return clip.frames[ent.anim_frame] or clip.frames[1] or 1
  end

  return anim
end

return M
