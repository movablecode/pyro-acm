-- tests/run_all.lua — Headless unit test suite for ACM (runs under `luajit tests/run_all.lua`)
package.path = "./?.lua;./?/init.lua;" .. package.path

local acm = require("init")

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("  [PASS] " .. name)
  else
    failed = failed + 1
    print("  [FAIL] " .. name .. " -> " .. tostring(err))
  end
end

local function assert_eq(a, b, msg)
  if a ~= b then
    error((msg or "assert_eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2)
  end
end

print("=== ACM v" .. acm.VERSION .. " unit tests ===")

-- 1. Entity / Pools
test("entity: default capacities match spec", function()
  local p = acm.entity.new_pools()
  local st = p:stats()
  assert_eq(st.pbullet.cap, 256)
  assert_eq(st.ebullet.cap, 1024)
  assert_eq(st.enemy.cap, 128)
  assert_eq(st.particle.cap, 512)
end)

test("entity: spawn, deferred kill, flush & reuse", function()
  local p = acm.entity.new_pools({ enemy = 2 })
  local e1 = assert(p:spawn("enemy", { x = 10, hp = 5 }))
  local e2 = assert(p:spawn("enemy", { x = 20, hp = 3 }))
  assert_eq(p:count("enemy"), 2)
  assert_eq(e1.max_hp, 5)
  local e3, err = p:spawn("enemy", { x = 30 })
  assert_eq(e3, nil)
  assert_eq(err, "pool_full")
  assert_eq(p.dropped.enemy, 1)
  assert_eq(p.warned.enemy, 1)

  -- Deferred kill does not shrink count until flush
  assert_eq(p:kill(e1), true)
  assert_eq(p:count("enemy"), 2)
  assert_eq(p:flush(), 1)
  assert_eq(p:count("enemy"), 1)

  local e4 = assert(p:spawn("enemy", { x = 40 }))
  assert_eq(e4.x, 40)
  assert_eq(p:count("enemy"), 2)
end)

test("entity: overwrite_oldest policy for particles", function()
  local p = acm.entity.new_pools({ particle = 2 })
  local a = assert(p:spawn("particle", { x = 1 }))
  local b = assert(p:spawn("particle", { x = 2 }))
  local c = assert(p:spawn("particle", { x = 3 }))
  assert(c ~= nil)
  assert_eq(p:count("particle"), 2)
  assert_eq(p.dropped.particle, 1)
  assert(a.x == 3 or b.x == 3)
end)

-- 2. Anim FSM
test("anim: sheet slicing, priority lock (die > hit > move > idle), once->next", function()
  local a = acm.anim.new()
  local sh = a.define_sheet("hero", { tw = 16, th = 16, cols = 4, rows = 1 })
  assert_eq(#sh.frames, 4)
  assert_eq(sh.frames[3].x, 32)
  a.define("hero", {
    idle = { frames = { 1, 2 }, fps = 10, loop = "loop" },
    move = { frames = { 2, 3 }, fps = 10, loop = "loop" },
    hit  = { frames = { 4 }, fps = 10, loop = "once", next = "idle" },
    die  = { frames = { 3, 4 }, fps = 10, loop = "once" },
  })
  local ent = { sprite_id = "hero", anim_state = "idle", anim_frame = 1, anim_t = 0 }
  assert_eq(a.set_state(ent, "idle"), false)
  assert_eq(a.set_state(ent, "move"), true)
  assert_eq(a.set_state(ent, "hit"), true)
  assert_eq(a.set_state(ent, "move"), false, "move cannot interrupt hit")
  a.update(ent, 0.2)
  assert_eq(ent.anim_state, "idle", "hit once transitions to next=idle")
  assert_eq(a.set_state(ent, "die"), true)
  assert_eq(a.set_state(ent, "hit"), false, "hit cannot interrupt die")
end)

-- 3. Collision
test("collision: circle, aabb, circle-aabb & bitmask", function()
  local c = acm.collision
  assert_eq(c.circle_vs_circle(0, 0, 5, 8, 0, 5), true)
  assert_eq(c.circle_vs_circle(0, 0, 5, 11, 0, 5), false)
  assert_eq(c.aabb_vs_aabb(0, 0, 10, 10, 8, 0, 10, 10), true)
  assert_eq(c.aabb_vs_aabb(0, 0, 10, 10, 12, 0, 10, 10), false)
  assert_eq(c.circle_vs_aabb(10, 0, 6, 0, 0, 10, 10), true)
  assert_eq(c.circle_vs_aabb(20, 0, 6, 0, 0, 10, 10), false)

  local a = { kind = "pbullet", col_group = "pbullet", col_mask = c.GROUPS.enemy }
  local b = { kind = "enemy", col_group = "enemy" }
  local d = { kind = "player", col_group = "player" }
  assert_eq(c.mask_allows(a, b), true)
  assert_eq(c.mask_allows(a, d), false)
end)

test("collision: grid broadphase & fast-path switch + swept substep", function()
  local pools = acm.entity.new_pools({ pbullet = 64, ebullet = 1024, enemy = 64 })
  local col = acm.collision.new({ cell_size = 32, fast_path_limit = 16 })
  local hits = 0
  col.on("pbullet", "enemy", function(b, e)
    hits = hits + 1
    pools:kill(b)
  end)

  -- Small count -> direct fast-path
  pools:spawn("pbullet", { x = 10, y = 10, r = 4 })
  pools:spawn("enemy", { x = 10, y = 10, r = 8 })
  col.resolve(pools)
  assert_eq(col.last_mode, "direct")
  assert_eq(hits, 1)
  pools:flush()

  -- Large count -> grid broadphase
  hits = 0
  for i = 1, 10 do
    pools:spawn("pbullet", { x = i * 40, y = 10, r = 4 })
    pools:spawn("enemy", { x = i * 40, y = 10, r = 8 })
  end
  col.resolve(pools)
  assert_eq(col.last_mode, "grid")
  assert_eq(hits, 10)

  -- High-speed tunneling prevention
  local fast = { x = 100, y = 0, prev_x = 0, prev_y = 0, col_shape = "circle", col_r = 4 }
  local target = { x = 50, y = 0, prev_x = 50, prev_y = 0, col_shape = "circle", col_r = 4 }
  assert_eq(acm.collision.overlap(fast, target), true)
end)

-- 4. Bullets
test("bullets: aimed / fan / ring / spiral / wave + update cull", function()
  local pools = acm.entity.new_pools()
  local st = {}
  assert_eq(acm.bullets.fire(pools, { pattern = "aimed", x = 0, y = 0, target_x = 100, target_y = 0, speed = 100 }), 1)
  assert_eq(acm.bullets.fire(pools, { pattern = "fan", x = 0, y = 0, count = 5, spread_deg = 60, speed = 100 }), 5)
  assert_eq(acm.bullets.fire(pools, { pattern = "ring", x = 0, y = 0, count = 8, speed = 100 }), 8)
  assert_eq(acm.bullets.fire(pools, { pattern = "spiral", x = 0, y = 0, count = 4, speed = 100, phase_step_deg = 20 }, st), 4)
  assert(st._spiral_phase > 0)
  assert_eq(acm.bullets.fire(pools, { pattern = "wave", x = 100, y = 100, count = 2, wave_amp = 40, speed = 100 }), 2)
  assert_eq(pools:count("ebullet"), 20)

  -- Move far off-screen with big dt -> culled
  acm.bullets.update(pools, "ebullet", 10.0, 640, 480)
  pools:flush()
  assert_eq(pools:count("ebullet"), 0)
end)

-- 5. Particles
test("particles: ring buffer overwrite & lifetime fade", function()
  local ps = acm.particles.new({ max = 5 })
  ps.define("spark", { count = 4, speed_min = 10, speed_max = 10, life_min = 1, life_max = 1, alpha0 = 1, alpha1 = 0 })
  local det_rng = function() return 0.5 end
  assert_eq(ps.emit("spark", 0, 0, { rng = det_rng }), 4)
  assert_eq(ps.emit("spark", 0, 0, { rng = det_rng }), 4)
  assert_eq(ps.active_count, 5)
  assert_eq(ps.overflow_count, 3)
  ps.update(0.5)
  assert_eq(ps.active_count, 5)
  ps.update(0.6)
  assert_eq(ps.active_count, 0)
end)

-- 6. Tilemap & Camera
test("tilemap/camera: parallax, clamp, shake, solid lookup", function()
  local cam = acm.tilemap.new_camera({ w = 100, h = 100, world_w = 200, world_h = 200, scroll_vx = 150 })
  cam.update(1.0)
  assert_eq(cam.x, 100, "camera clamped to world_w - w")
  cam.shake(10, 0.5)
  cam.update(0.1, function() return 1.0 end)
  local rx, ry = cam.render_pos()
  assert(rx > cam.x and ry > cam.y)

  local map = acm.tilemap.new_map({
    tile_w = 16, tile_h = 16, cols = 2, rows = 2,
    layers = {
      { name = "bg", parallax_x = 0.5, parallax_y = 0.5 },
      { name = "solid", data = { 0, 1, 0, 0 } },
    },
  })
  local lx, ly = map.layer_camera(map.get_layer("bg"), 100, 40)
  assert_eq(lx, 50)
  assert_eq(ly, 20)
  assert_eq(map.is_solid(4, 4), false)
  assert_eq(map.is_solid(20, 4), true)
end)

-- 7. Scene & fixed_dt accumulator
test("scene: stack push/pop/go & fixed_dt clamp", function()
  local log = {}
  local mgr = acm.scene.new_manager({ fixed_dt = 1/60, max_dt = 0.05, max_steps = 4 })
  mgr.register("stage", {
    enter = function() log[#log+1] = "stage:enter" end,
    pause = function() log[#log+1] = "stage:pause" end,
    resume = function() log[#log+1] = "stage:resume" end,
    exit = function() log[#log+1] = "stage:exit" end,
    update = function() log[#log+1] = "stage:u" end,
  })
  mgr.register("pause", {
    enter = function() log[#log+1] = "pause:enter" end,
    exit = function() log[#log+1] = "pause:exit" end,
  })
  mgr.go("stage")
  assert_eq(mgr.current_name(), "stage")
  local steps = mgr.frame(1.0) -- clamped to 0.05 -> 3 steps at 1/60
  assert_eq(steps, 3)
  mgr.push("pause")
  assert_eq(mgr.depth(), 2)
  assert_eq(mgr.current_name(), "pause")
  mgr.pop()
  assert_eq(mgr.depth(), 1)
  assert_eq(mgr.current_name(), "stage")
end)

-- 8. Save (mocked pyro.fs)
test("save: submit_score ranking, atomic write & fail-open corrupt load", function()
  local files = {}
  local mock_fs = {
    read = function(p) return files[p] end,
    write = function(p, c) files[p] = c; return true end,
    rename = function(src, dst) files[dst] = files[src]; files[src] = nil; return true end,
  }
  local s = acm.save.new({ path = "save.lua", max_scores = 2, fs = mock_fs })
  s.load()
  local ok1, r1 = s.submit_score("AAA", 100, 1)
  local ok2, r2 = s.submit_score("BBB", 300, 2)
  local ok3, r3 = s.submit_score("CCC", 50, 1)
  assert_eq(ok1, true); assert_eq(r1, 1)
  assert_eq(ok2, true); assert_eq(r2, 1)
  assert_eq(ok3, false); assert_eq(r3, nil)
  assert_eq(s.flush(), true)
  assert(files["save.lua"] ~= nil)
  assert_eq(files["save.lua.tmp"], nil)

  local s2 = acm.save.new({ path = "save.lua", max_scores = 2, fs = mock_fs })
  s2.load()
  assert_eq(s2.highscores()[1].name, "BBB")
  assert_eq(s2.highscores()[1].score, 300)

  -- Corrupt file fails open
  files["save.lua"] = "{ bad syntax !!!"
  local s3 = acm.save.new({ path = "save.lua", fs = mock_fs })
  local data, err = s3.load()
  assert(err ~= nil)
  assert_eq(#data.highscores, 0)
end)

-- 9. World integration & 1000+ bullet stress check
test("world: integrated update handles 1000+ bullets cleanly", function()
  local w = acm.world.new({ w = 1280, h = 720 })
  local spawned = 0
  for i = 1, 64 do
    spawned = spawned + w:fire({ pattern = "ring", x = 640, y = 360, count = 16, speed = 80 })
  end
  assert_eq(spawned, 1024)
  assert_eq(w.pools:count("ebullet"), 1024)
  -- Overflow is dropped cleanly (policy = drop_new)
  local extra = w:fire({ pattern = "aimed", x = 640, y = 360, speed = 80 })
  assert_eq(extra, 0)
  assert_eq(w.pools.dropped.ebullet, 1)
  w:update(1/60)
  assert_eq(w:count("ebullet"), 1024)
  -- Convenience delegates: each, clear_bullets, emit, shake, clear
  local seen = 0
  w:each("ebullet", function() seen = seen + 1 end)
  assert_eq(seen, 1024)
  local cleared = w:clear_bullets("enemy")
  assert_eq(cleared, 1024)
  assert_eq(w:count("ebullet"), 0)
  w.particles.define("puff", { count = 3, speed_min = 10, speed_max = 10, life_min = 0.5, life_max = 0.5 })
  assert_eq(w:emit("puff", 10, 20), 3)
  w:shake(5, 0.25)
  assert(w.camera.shake_mag >= 5)
  w:clear()
  assert_eq(w.particles.active_count, 0)
end)

-- 10. Debug Output Workarea TUI tab (v0.1.2)
test("debug_output: ring buffer cap, print wrap/unwrap, dirty-only flush, pyro.log tail", function()
  local writes = {}
  local opened_opts = nil
  local prev_pyro = _G.pyro
  _G.pyro = {
    tui = {
      open = function(opts)
        opened_opts = opts
        return 42
      end,
    },
    term = {
      write = function(tid, data)
        writes[#writes + 1] = { tid = tid, data = data }
      end,
    },
    fs = {
      read = function(p)
        if p == "/mock/pyro.log" then
          return "line1\nline2\nline3\nadapter=gpu\n"
        end
        return nil
      end,
    },
  }

  local dbg = acm.debug_output.new({
    max_lines = 12,
    tail_lines = 2,
    tail_interval = 1.0,
    log_path = "/mock/pyro.log",
  })
  assert_eq(dbg:open(), true)
  assert_eq(opened_opts.kind, "workarea")
  assert_eq(opened_opts.title, "Debug Output")
  assert_eq(opened_opts.confirm_close, false)
  assert_eq(dbg.tab_id, 42)
  assert_eq(dbg.flush_count, 1)

  -- Unchanged tick must NOT rewrite (zero 60fps overhead)
  assert_eq(dbg:tick(0.016), false)
  assert_eq(dbg.flush_count, 1)

  -- Ring buffer caps at max_lines
  for i = 1, 20 do dbg:info("msg-" .. i) end
  assert_eq(dbg:line_count(), 12)
  local list = dbg:lines()
  assert(list[1].text:find("msg%-9"), "oldest retained should be msg-9, got " .. list[1].text)
  assert(list[12].text:find("msg%-20"), "newest should be msg-20, got " .. list[12].text)

  -- Wrap & unwrap print
  local orig_print = _G.print
  assert_eq(dbg:wrap_print(), true)
  dbg:log("err", "boom-red")
  assert_eq(dbg:flush(), true)
  assert_eq(dbg.flush_count, 2)
  local rendered = writes[#writes].data
  assert(rendered:find("boom%-red"), "rendered output should include error text")
  assert(rendered:find("\27%[1;31m"), "error line should use ANSI red")
  assert(rendered:find("adapter=gpu"), "rendered output should include pyro.log tail")
  assert(rendered:find("line3"), "tail_lines=2 should include line3")
  assert_eq(rendered:find("line1"), nil, "tail_lines=2 should exclude line1")

  -- Deduplicated error_once prevents 60Hz spam
  dbg:error_once("dup-err")
  dbg:error_once("dup-err")
  local dup_hits = 0
  for _, e in ipairs(dbg:lines()) do
    if e.text:find("dup%-err") then dup_hits = dup_hits + 1 end
  end
  assert_eq(dup_hits, 1)

  dbg:close()
  assert_eq(_G.print, orig_print, "close() must restore original _G.print")
  _G.pyro = prev_pyro
end)

test("debug_output: missing pyro.log fallback & opt-out (debug_output = false)", function()
  local prev_pyro = _G.pyro
  local open_calls = 0
  _G.pyro = {
    tui = { open = function() open_calls = open_calls + 1; return 99 end },
    term = { write = function() end },
  }

  local dbg_missing = acm.debug_output.new({ log_path = "/nonexistent/pyro.log" })
  dbg_missing:refresh_tail(true)
  local ansi = dbg_missing:render_ansi()
  assert(ansi:find("pyro.log 없음"), "missing log should render fallback notice")

  local dbg_off = acm.debug_output.new({ debug_output = false })
  assert_eq(dbg_off:open(), false)
  assert_eq(open_calls, 0, "opt-out must not open tab")
  dbg_off:info("ignored")
  assert_eq(dbg_off:line_count(), 0)
  _G.pyro = prev_pyro
end)

test("debug_output: delegates to pyro.debug_output API when available (v0.9.12+)", function()
  local prev_pyro = _G.pyro
  local prev_print = _G.print
  local core_opened, core_open_arg, core_logs, tui_opened, orig_printed = 0, nil, {}, 0, {}
  _G.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    orig_printed[#orig_printed + 1] = table.concat(parts, "\t")
  end
  _G.pyro = {
    debug_output = {
      open = function(opts) core_opened = core_opened + 1; core_open_arg = opts; return true end,
      log = function(lvl, msg) core_logs[#core_logs + 1] = { lvl = lvl, msg = msg } end,
    },
    tui = { open = function() tui_opened = tui_opened + 1; return 1 end },
  }

  local dbg = acm.debug_output.new({ debug_output_title = "Custom Debug" })
  assert_eq(dbg:open(), true)
  assert_eq(core_opened, 1)
  assert_eq(core_open_arg.title, "Custom Debug")
  assert_eq(tui_opened, 0, "must not open duplicate Workarea tab when core API exists")
  dbg:wrap_print()
  dbg:info("hello-core")
  dbg:warn("warn-core")
  dbg:error("err-core")
  print("once-only")
  dbg:unwrap_print()
  assert_eq(#core_logs, 3, "print() must not duplicate via pyro.debug_output.log in delegation mode")
  assert_eq(core_logs[1].lvl, "info")
  assert_eq(core_logs[1].msg, "hello-core")
  assert_eq(core_logs[2].lvl, "warn")
  assert_eq(core_logs[3].lvl, "err")
  assert_eq(#orig_printed, 1)
  assert_eq(orig_printed[1], "once-only")
  _G.print = prev_print
  _G.pyro = prev_pyro
end)

test("debug_output: delegation falls back to print() when pyro.debug_output.log is missing (no recursion)", function()
  local prev_pyro = _G.pyro
  local prev_print = _G.print
  local printed = {}
  local core_opened = 0
  _G.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(parts, "\t")
  end
  _G.pyro = {
    -- Core ignores opts argument and does not expose .log()
    debug_output = {
      open = function() core_opened = core_opened + 1; return true end,
    },
  }

  local dbg = acm.debug_output.new()
  assert_eq(dbg:open(), true)
  assert_eq(core_opened, 1)
  dbg:wrap_print()
  dbg:info("i-msg")
  dbg:warn("w-msg")
  dbg:error("e-msg")
  print("user-print")
  dbg:unwrap_print()

  assert_eq(#printed, 4, "expected 3 fallback logs + 1 user print")
  assert_eq(printed[1], "[ACM][INFO] i-msg")
  assert_eq(printed[2], "[ACM][WARN] w-msg")
  assert_eq(printed[3], "[ACM][ERR] e-msg")
  assert_eq(printed[4], "user-print")

  _G.print = prev_print
  _G.pyro = prev_pyro
end)

test("debug_output: inst.run() logs startup, scene transition, error, and fails open on tui error", function()
  local prev_pyro = _G.pyro
  local captured_opts = nil
  _G.pyro = {
    tui = { open = function() error("tui unavailable") end },
    game = {
      start = function(o)
        captured_opts = o
        o.on_frame(1/60)
        o.on_close()
        return true
      end,
    },
  }

  local inst = acm.new({ title = "TestGame", w = 320, h = 240, backend = "cpu" })
  inst.scenes.register("boot", {
    draw = function() error("render boom") end,
  })
  inst.scenes.go("boot")
  local ret = inst.run()
  assert_eq(ret, true)
  assert(captured_opts ~= nil)

  local all_text = {}
  for _, e in ipairs(inst.debug_output:lines()) do all_text[#all_text + 1] = e.text end
  local joined = table.concat(all_text, "\n")
  assert(joined:find("ACM v0%.1%.3 starting"), "should log ACM version")
  assert(joined:find("go: boot"), "should log scene transition")
  assert(joined:find("on_frame:.*render boom"), "should capture on_frame error")
  assert(joined:find("game window closed"), "should log close")
  _G.pyro = prev_pyro
end)

print(string.format("=== Result: %d passed, %d failed ===", passed, failed))
if failed > 0 then os.exit(1) end
