# Core-rebuild story 053 (Castle: items), evidence, pass 1 (2026-12-14)

Scope of pass 1: the GDScript half of Items under ADR-0007 section 1 ("Items, the split", owner 2026-11-22): the
reliable item event kinds in NetEventCodec and the odds roll at pickup. Item use, effects on DriveState, items in
flight and boxes are native per ADR-0007 and wait for a coordinator decision on the native item stage (see the
story's Files section and the hand-back).

## Acceptance criteria
| AC | Status | Evidence |
|---|---|---|
| Boxes and routes | open | needs the native item stage and CourseBuilder box_route/box_along baking |
| Events | PASS | `tests/unit/items/item_events_test.gd` (9 tests): kinds 5 ITEM_USE 30 B, 6 BOX_TAKE 9 B, 7 BOX_TAKEN 9 B; golden bytes; round trips with edges; owner_slot (ITEM_USE owner, BOX_TAKE slot, BOX_TAKEN OWNER_HOST = -2); refusals |
| Behaviour kept | open | needs the native item stage (hook_apply_event ITEM_HIT -> DriveState.hit()) and race wiring |
| Budget | open | no per-tick item code exists yet to bench |

Not yet bound to the protocol VERSION: ADR-0006 section 4 says adding a kind bumps VERSION; the bump (10 -> 11) is
left to the coordinator because no code sends the new kinds yet.

## Files here
- `parse-check.txt`: parse check of every changed .gd (all ok).
- `unit-items-networking.txt`: tests/unit/items + tests/unit/networking, 222 cases, 0 failures.
- `mutants.txt`: 8 named mutants (M1-M8), all killed; files restored inside the same godot.lock hold.
- `unit-all.txt`: tests/unit with --continue, 1695 cases, 0 failures.
- `core_greps.txt`, `native_exit_safety.txt`, `build_native_check.txt`: PASS.
- `regression.txt`: tools/regression.sh, 11 checks, sole FAIL the expected `track_check_mesh castle_circuit` (mesh.slope route main sample 767; log at production/qa/regression/20261214-030637/, gitignored); trace compare vs golden PASS (golden 49451054... unchanged).

## Run and observe
Nothing is observable yet: no scene draws or uses items in the new core (the new kinds have no sender and the odds
roll no caller), so no screenshot was taken.

## Tests and the mutant each kills
- item_events_test: M1 (ITEM_USE owner_slot reads target), M2 (BOX_TAKEN owner_slot is the slot), M3 (BOX_TAKE
  wants byte unchecked), M4 (ITEM_USE encode skips the target check), M5 (ITEM_USE size 29).
- item_pickup_roll_test: M6 (roll seed ignores take count), M7 (roll does not count takes), M8 (roll ignores place).
