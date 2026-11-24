# Story 011 engine check (2026-11-24): no build or 4.8 API defect; 3 defects, 12 advisories

## Defects
- **D1. One refusal test per bound method.**
  - Missing for: `set_snapshot`, `grant_boost` and the 9 getters.
  - Also missing: input refusals for a non-finite `set_snapshot`, `grant_boost` and `drive` row.
  - Match the exact engine text per return type.
- **D2. `drive_native` has no `built` guard.**
  - On an unbuilt or disposed object it reads empty vectors out of bounds.
  - Fix: add `if (!built) return;` (no print, no allocation).
  - Document that the caller guarantees `DRIVER_STRIDE` finite floats and a finite `dt` ≥ 0.
- **D3. `SurfaceType.pack_native` reads `float(get(key))` with no check that the key exists.**
  - Fix: if `key` is not in `self`, `push_error` and append NaN, so the native check names the column.

## Advisories
- **A1.** StringName keys are rejected with a misleading message. Accept them, or say "keys must be String".
- **A2.** Add explicit includes of `array.hpp`, plus `packed_float32_array.hpp` in `drive_state.cpp`.
- **A3.** Loop over `ptr()` once in the bound `drive` finite check.
- **A4.** Keep float32-exact values in exact-equality tests.
- **A7.** Document that `reset()` clears `unknown_surface_count`, or keep the counter per race.
- **A8.** Document that `surface_row_keys()` allocates (load time and tests only).
- **A9.** Bind `DRIVER_STRIDE` and assert it in the fixtures' `row()`.
- **A10.** Fix the stale "Filled by story 011" comment on `race_sim.cpp:590` (start logic belongs to stories 016 to 020).
- **A11.** Document that `SurfaceSet.pack_native()` needs `load_checked()` first, or check neutral rows natively.
- **A12.** Optional: share `inum`/`num`/`check_key` in `core/packed_check.h`.
