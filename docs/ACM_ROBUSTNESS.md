# ACM Robustness Principles (`ACM_ROBUSTNESS.md`)

> **Core rule:** A hardcoded limit, a validation check, or an environment difference (missing TUI/audio/fs, sandboxed OS, malformed data) must **never crash or freeze** an ACM game.

Aligned with Pyro core's **`docs/PYRO_ROBUSTNESS.md`**, ACM enforces six principles across its pure-Lua middleware and games built on it:

| # | Principle | Rule for ACM & Games |
|---|---|---|
| **1** | **Fail-open optional subsystems** | Wrap `pyro.tui`, `pyro.term`, `pyro.fs`, `pyro.sound`/`pyro.music`, and `io.open` calls in `pcall`. |
| **2** | **No hardcoded limits** | Expose capacities/thresholds via `opts` with safe defaults (never assume fixed screen/GPU/audio limits). |
| **3** | **Validate & clamp at one boundary** | Clamp `dt`, coordinates, colors, and pool sizes once at entry. |
| **4** | **Errors are data** | Prefer returning `false, err` over `error()`/`assert()` during live play; log via Debug Output (`dbg:error_once`). |
| **5** | **Avoid runtime `assert`/`error`** | Restrict `assert()` to explicit developer setup/registration errors. |
| **6** | **Bounded loops & fixed-size buffers** | Cap accumulator steps (`max_steps`), particle/log ring buffers, and pool sizes (`drop_new` / `overwrite_oldest`). |

## Code Audit Findings (`v0.1.3`) & Suggested Fixes
| File:Line | Finding | Severity | Suggested Fix |
|---|---|---|---|
| `init.lua:59` | `assert(pyro and pyro.game ...)` throws inside `inst.run()`. | Low | Return `false, "pyro.game.start unavailable"` (or document as caller contract). |
| `init.lua:115` | `error(ret, 0)` re-throws `pyro.game.start` error after logging it. | Medium | Consider returning `false, ret` so host launchers can display the error gracefully. |
| `modules/save.lua:95,117` | `io.open` calls are not wrapped in `pcall` (sandboxed/read-only fs). | Low | Wrap `io.open`/`write`/`close` in `pcall` and return `nil, err` consistently. |
| `modules/scene.lua:39,55` | `assert(mgr.registry[name], "unknown scene: ...")` crashes on typo/missing scene during gameplay. | Medium | Return `nil, "unknown scene: ..."` and log via `on_transition`/Debug Output instead of crashing the frame loop. |
| `modules/anim.lua:22-27,51-52` | Setup `assert()` calls (acceptable at load time, risky if data-pack driven). | Low | Optionally validate via a pack-load helper returning `false, err`. |
| `modules/collision.lua:20`, `scene.lua:84`, `save.lua:167`, `anim.lua:124` | All 4 `while` loops are **strictly bounded** (halves ints, `max_steps=4`, pops tail, `step_dt > 0`). | OK | Keep current guards; add unit test if `step_dt` calculation changes. |
| `modules/entity.lua:6-12`, `collision.lua:15`, `debug_output.lua:13-16` | Default capacities (`pbullet=256`, `ebullet=1024`, `particle=512`, `FAST_PATH_PAIR_LIMIT=512`, `DEFAULT_MAX_LINES=500`, `TAIL_READ_BYTES=16384`). | OK | Already overridable via `opts` (except `TAIL_READ_BYTES` — consider exposing if needed). |

## See Also
- Pyro core: `docs/PYRO_ROBUSTNESS.md`
- ADM: `docs/ADM_ROBUSTNESS.md`
