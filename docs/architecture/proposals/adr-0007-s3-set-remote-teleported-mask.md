# Proposal: ADR-0007 §3 — `set_remote` takes a `teleported_mask`

Status: proposed (story 050, deviation D4; coordinator decision under delegation, for owner review). Amends ADR-0007 §3, stage 5.

## Why

Story 050 keys a remote kart in the contact broadphase from a CourseProgress that RaceSim runs on the remote's drawn pose
(the wire `distance` is held while the owner is off course and the wire has no off-course bit, so it cannot be the key). That
progress must be relocated by full search when the drawn pose jumps (RemoteKartView reports `teleported` on a new teleport
epoch); otherwise it walks from the old sector and goes off course. RaceSim learns of the jump through a third argument.
It defaults to 0, so every existing two-argument call keeps its meaning. REMOTE_STRIDE and the row layout (ADR-0003) are
unchanged. Implemented in commit f10ce331 (`native/src/race/race_sim.cpp` `set_remote`, `remote_progress_update`).

## Current text (ADR-0007 §3, stage table, row 5)

> | 5 | `set_remote(remote_snaps_packed: PackedFloat32Array, contact_eligible_mask: int)` | Remote karts' sampled poses from `RemoteKartSet.sample_into` (SIM cursor), and the mask of remote slots eligible for contact. | Stores the remote poses for this tick (copied into native structs; the array is not kept). | 11 (inputs) |

## Replacement text

> | 5 | `set_remote(remote_snaps_packed: PackedFloat32Array, contact_eligible_mask: int, teleported_mask: int = 0)` | Remote karts' sampled poses from `RemoteKartSet.sample_into` (SIM cursor), the mask of remote slots eligible for contact, and the mask of remote slots whose drawn pose teleported this sample (`RemoteKartSet.teleported_mask()`). | Stores the remote poses for this tick (copied into native structs; the array is not kept). With a course, steps each eligible remote slot's CourseProgress on its pose (relocated by search on its first eligible sample and on a teleported bit); that distance is the slot's broadphase key, NaN while off course. | 11 (inputs) |

The §3 code sample `sim.set_remote(remote_snaps_packed, contact_eligible_mask)` stays valid; optionally add
`, remotes.teleported_mask()`.

## Test pin

`tests/unit/race/race_sim_factory_test.gd` `SIGNATURES["set_remote"]` now lists three arguments, citing this proposal. If the
owner rejects it, the alternative is a separate bound call before `set_remote` (no ADR §3 signature change), one native edit.
