#pragma once
/// RaceSim: the native race tick (ADR-0007 section 3; core-rebuild stories 068 and 012). It owns the eight stage
/// calls and their order assertion, the double-buffered outputs, the event pair, the stage timers, the slot roles and
/// the race-flow calls. With a body setup (below) it also owns one DriveState and one KartBody per non-remote slot:
/// `step_drive` feeds each DriveState from its body, `step_bodies` steps each body and `step_progress_items_hazards` copies
/// each body's air events into its DriveState (step 13, story 019). Contact, progress and the other hooks stay empty; the
/// stories named on each hook fill them.

#include "collision/collision_query.h"
#include "course/course_progress.h"
#include "course/course_runtime.h"
#include "drive/drive_state.h"
#include "kart/kart_body.h"
#include "kart/kart_contact_solver.h"
#include "race/race_layout.h"

#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace godot {

/// The native race simulation. Built with the bound static `RaceSim.create(setup)` (checked first by
/// `RaceSim.validate_packed(setup)`, which runs the same C++ validation); `.new()` gives an unbuilt object whose bound
/// methods all refuse, except `dispose()` (silent no-op) and `is_built()`.
///
/// Caller contract (ADR-0007 section 3), repeated on the bound methods:
///  - One caller, one phase: the composition root physics tick, on the main thread, calling the eight stages in order.
///  - Refresh every array reference you take from the output accessors each tick. A held array is a copy-on-write
///    snapshot of its tick and is never corrupted; keeping one longer costs one copy per held array.
///  - Never write through an array an accessor returned, and never pass one back in as an input.
///  - No bound method writes through a packed argument, and none keeps a reference to one: inputs are read through
///    `ptr()` and copied into native structs.
///
/// Output buffers are pairs (A, B). A tick writes the buffer that the previous `end_tick()` did not publish: the published
/// buffer alternates at each `end_tick()`. Consumers must not infer the buffer from the tick number (ticks need only
/// increase, and `place` writes the published buffer between ticks). A consumer may hold the published arrays across the
/// next tick. The event pair is cleared at `begin_tick` (the buffer of tick N-2), never in `end_tick`, because a consumer
/// that refreshes after `end_tick` still holds tick N-1's arrays when `end_tick` runs.
///
/// A refused stage call changes no state and leaves the tick open at the same stage. The caller finishes the tick (retries
/// the stage with valid arguments, then calls the rest) or keeps calling; there is no `abandon_tick()` here. Whether the
/// composition root needs one for a restart is story 050's decision.
///
/// Hot reload: when the extension is unloaded every live RaceSim has its `built` flag cleared (`release_all`); call
/// `create()` again afterwards. RaceSim creates no RID itself, but with bodies it holds KartBody objects whose QueryCursors own
/// engine Resources: `release_all` drops them (`dispose()` on each body) and so must run before `g_servers_alive` is cleared
/// (`register_types.cpp`). The setup's CollisionQuery is the caller's: dispose the RaceSim before the query; a query disposed first makes
/// every `begin_tick` refuse (one error per tick, no state change).
class RaceSim : public RefCounted {
	GDCLASS(RaceSim, RefCounted)

public:
	/// GDScript: `RaceSim.validate_packed(setup: Dictionary) -> String`. "" when valid, else one message naming the key.
	/// Keys: `schema_version` (int, 1), `slot_count` (int, 1..32), `slot_roles` (PackedInt32Array of slot_count roles:
	/// 0 local, 1 bot, 2 remote), `seeds` (PackedInt64Array, 1..64 per-consumer seeds) and `event_capacity` (int, 1..4096).
	/// Body setup (story 012), optional but all five keys together or none: `slot_vehicles` (an untyped Array, not a typed Array[Dictionary], of `slot_count` entries: a
	/// `VehicleStats.pack_native()` Dictionary for every local and bot slot; for a remote slot null, or a VehicleStats.pack_native()
	/// Dictionary that gives the remote kart its contact shape and builds no body (story 023, owner 2026-12-04; null: that kart
	/// takes no part in contact)), `config`
	/// (`KartPhysicsConfig.pack_native()`), `surfaces` (`SurfaceSet.pack_native()`), `walls` (`WallAttrSet.pack_native()`,
	/// a PackedFloat64Array: the course wall attribute table, TD-020) and `query` (a built CollisionQuery,
	/// kept by reference and not owned: the caller disposes it after `dispose()` of this object). Every packed part is
	/// validated by the KartBody and DriveState validators and the problem names the slot. `walls` is checked by
	/// `KartBody.validate_wall_attrs` ("setup.walls: ...") and against every slot's vehicle by the per-vehicle E-24 check of
	/// `KartBody.set_wall_attrs` ("setup.slot_vehicles[i]: setup.walls: ..."), so `create()` refuses before it builds anything; it
	/// then gives the table to every body with `set_wall_attrs`. Without the five keys no body
	/// exists and the stage hooks only count their calls (the skeleton of story 068).
	/// Unknown keys are refused. Load time only (allocates).
	static String validate_packed(const Dictionary &p_packed);
	/// GDScript: `RaceSim.create(setup: Dictionary) -> RaceSim`. Same validation as `validate_packed`; null with an error
	/// on failure. Sizes every buffer. Load time only (allocates).
	static Ref<RaceSim> create(const Dictionary &p_packed);
	/// GDScript: `RaceSim.live_count() -> int`. Test-only: built RaceSim objects alive now.
	static int64_t live_count();
	/// Clears `built` on every live RaceSim (hot reload and exit). Called from `uninitialize_module(SCENE)`. Not bound.
	static void release_all();

	/// GDScript: `is_built() -> bool`. The one bound method (with `dispose`) that does not refuse on `!built`.
	bool is_built() const;
	/// GDScript: `dispose() -> void`. Frees the buffers and clears `built`. Idempotent: a silent no-op when unbuilt.
	void dispose();

	// ---- The eight stages (ADR-0007 section 3). Each is refused (ERR_FAIL, debug and release) when called out of order. ----

	/// GDScript: `begin_tick(tick: int) -> void`. Stage 1. `tick >= 0` and greater than the last tick (a repeated or lower tick is
	/// refused before any state changes); native computes t = tick * SIM_DT. Applies the pending `hold` mask, clears the working
	/// event buffer (the one tick N-2 published) and resets per-tick scratch. Later stories add their per-tick resets here.
	void begin_tick(int64_t p_tick);
	/// GDScript: `apply_events(headers: PackedInt32Array, payload: PackedFloat32Array) -> void`. Stage 2. Received events
	/// (rows of slot, kind, payload offset; layout in race_layout.h). A malformed row refuses the whole call. The arrays are
	/// read through `ptr()` and not kept; do not write through them or pass an output array back in. Slice an output pair to
	/// `event_count()` rows before passing it back in (a full-capacity pass-back is refused: its zero rows have an unknown kind).
	/// KNOCK rows (story 023; race_layout.h, 6 floats) are refused unless every field is finite, the strength is in [0, 1], the
	/// from slot is a whole number naming another slot of this race and the tick is a whole number; with bodies the header slot
	/// must have a body. With bodies each KNOCK is a received bump for its header slot (ADR-0003 section 8): dropped while the
	/// slot is held or FROZEN, or when its tick is earlier than the body's last teleport tick; otherwise the knock goes through
	/// the max-merge keyed by the from slot, the cooldown-gated speed loss runs, and a speed loss sets the slot's `bumped` bit
	/// for the end-of-tick snapshot. The slot's speed is refreshed, so this tick's `step_drive` reads it. Item hits: story 031.
	void apply_events(const PackedInt32Array &p_headers, const PackedFloat32Array &p_payload);
	/// GDScript: `step_drive(driver_input_packed: PackedFloat32Array) -> void`. Stage 3. Exactly one row of DRIVER_STRIDE
	/// floats per LOCAL slot in slot order; a wrong row count or width, or a non-finite value, refuses the call. Rows of held slots still reach the
	/// start-logic hook. With bodies, each local slot that is not held copies its body's speed, grounded flag and up into its
	/// DriveState and calls `drive_native` with the body's surface id and SIM_DT. Hooks filled by stories 016-020 (drive) and 054 (bot decisions, item use).
	void step_drive(const PackedFloat32Array &p_driver_input_packed);
	/// GDScript: `step_bodies() -> void`. Stage 4. Integrates every local and bot body that is not held, then updates its
	/// progress. With bodies, per slot: `KartBody::clear_events()`, `step_intent` with the slot's DriveState intent at t, then
	/// `write_row`, whose pose, velocity and speed become the slot's snapshot state. Hook filled by stories 013-015, 021.
	void step_bodies();
	/// GDScript: `set_remote(remote_snaps_packed: PackedFloat32Array, contact_eligible_mask: int, teleported_mask: int = 0) -> void`.
	/// Stage 5. One row of REMOTE_STRIDE floats per REMOTE slot in slot order, copied into native structs (the array is not kept).
	/// Bit i of the mask makes slot i contact-eligible; a bit for a slot that is not remote refuses the call. Story 050 (deviation D4):
	/// with a course, each contact-eligible remote slot runs its own CourseProgress on the drawn pose (relocated by full search
	/// on its first eligible tick and when bit s of `teleported_mask` is set, RemoteKartView.teleported), and its debug-cull key
	/// (shipped contact tests all pairs, ADR-0003 v6) is that progress's distance, NaN while off course (as `broadphase_key`). The wire `distance` is not used: an off-course
	/// owner sends a held distance and the wire has no off-course bit. Without a course every remote key is NaN. A teleported
	/// bit for a slot that is not remote refuses the call. REMOTE_STRIDE and the row layout are unchanged (ADR-0003).
	/// Example:
	///     var mask: int = remotes.sample_into_packed(t, RemoteKartView.Consumer.SIM, rows, states)
	///     sim.set_remote(rows, mask, remotes.teleported_mask())
	void set_remote(const PackedFloat32Array &p_remote_snaps_packed, int64_t p_contact_eligible_mask, int64_t p_teleported_mask = 0);
	/// GDScript: `step_contact() -> void`. Stage 6 (stories 022 and 023). Kart-vs-kart contact between the local and bot karts
	/// stepped this tick (not FROZEN) and the contact-eligible remote karts that carry a contact shape, at their pre-contact
	/// state. A pair of two remote karts is skipped. Each touching, closing local-remote pair emits one KNOCK event for the remote
	/// slot (header slot = the remote victim; payload: its knock share, strength, the local slot, the remote pose tick).
	void step_contact();
	/// GDScript: `step_progress_items_hazards() -> void`. Stage 7. With a course (story 051): each local and bot slot's lap from its
	/// CourseProgress, then KartRanking orders every slot (lap, distance, slot) into the rank field; `progress()` shows both after
	/// `end_tick`. Respawn, items and hazards are later stories. A course race has at most 12 slots (`validate_packed`).
	void step_progress_items_hazards();
	/// GDScript: `end_tick() -> void`. Stage 8. Writes the end-of-tick snapshot, projects the progress state (native doubles)
	/// into the progress buffer, closes the stage timers and swaps the output buffers. The stage-8 timer covers the snapshot and
	/// progress writes; the copy of the timers into their buffer and the swap are not in it. Does not touch the event pair.
	void end_tick();

	// ---- Race flow, between ticks only (after end_tick, before the next begin_tick) ----

	/// GDScript: `place(slot: int, pose_packed: PackedFloat32Array) -> void`. Start grid and debug only. `pose_packed` is
	/// PLACE_STRIDE floats (position, basis columns). Local and bot slots only. With bodies it places the body (grounded, speed 0,
	/// event bits reset), resets the slot's DriveState (race start, GDD 3.2) and takes the pose back from the body, so the
	/// snapshot shows the orthonormalised basis; a basis with no heading on its up plane is refused. Writes that slot's row (new pose, `teleported`) into the
	/// published snapshot buffer at once, so `snapshots()` shows it before the next tick (a held copy keeps the old row: one copy is
	/// paid, which is fine for the start grid), and the next tick's snapshot carries `teleported` again.
	void place(int64_t p_slot, const PackedFloat32Array &p_pose_packed);
	/// GDScript: `hold(slot_mask: int) -> void`. Bit i holds slot i from the next `begin_tick`: it does not integrate, but
	/// its driver row still reaches the start-logic hook. Persists until the next `hold`. Not the FROZEN state. Local and bot slots only.
	void hold(int64_t p_slot_mask);
	/// GDScript: `start_progress(slot: int, grid_index: int) -> bool`. Between ticks only, with a course (story 050). Resets the
	/// slot's CourseProgress to grid pose `grid_index` (`CourseRuntime.init_grid_progress`: lap 0, distance = s - lap_length) and
	/// writes that distance into the progress state of record. Call it after `place()` puts the kart on the same grid pose.
	/// False (refused) without a course, for a remote slot or a grid index outside [0, 12). Example:
	///     sim.place(slot, pose_packed); sim.start_progress(slot, grid_index)
	bool start_progress(int64_t p_slot, int64_t p_grid_index);
	/// GDScript: `has_course() -> bool`. True when the setup carried a `course` (stage 4 then runs CourseProgress per stepped slot).
	bool has_course() const;
	/// GDScript: `mark_resynced(slot_mask: int, next_tick: int) -> void`. Between ticks only (story 050, ADR-0001 section 5): after the race clock
	/// jumped over skipped ticks, each local or bot slot in the mask holds its state and its next snapshot carries `teleported`
	/// (its body's last teleport tick becomes the next tick, so bumps detected against the old pose are dropped). Unlike `place()`
	/// it resets nothing: speed, drive state and progress are kept. Remote slots in the mask are refused. Example:
	///     sim.mark_resynced(registry.simulated_mask(), clock.local_tick() + 1)
	/// `next_tick` is the first tick run after the jump (the jump target + 1), which must be after the last tick run: the
	/// ADR-0003 section 8 drop window starts there, so a received bump stamped at a skipped tick is dropped (review G1/LP2).
	void mark_resynced(int64_t p_slot_mask, int64_t p_next_tick);
	/// GDScript: `is_mirrored() -> bool`. The setup's `mirror` key (false when absent).
	bool is_mirrored() const;
	/// GDScript: `course_lap_length() -> float`. The course lap length the debug contact cull wraps at (0 without a course).
	double course_lap_length() const;
	/// GDScript: `configure_respawn(packed: Dictionary) -> String`. Between ticks only (ADR-0007 v2.2 section 3; story 051 part 2).
	/// Fall & Respawn tuning from `RespawnTuning.pack_native()`: `schema_version` (int, RESPAWN_SCHEMA_VERSION) and the float keys
	/// `fall_respawn_depth` (> 0), `fall_respawn_time`, `fall_respawn_delay`, `respawn_sink_time`, `respawn_immunity_time`,
	/// `respawn_speed_frac` (>= 0) and `fall_floor_y` (finite). Durations become ticks once (GDD F2: max(1, round(t / SIM_DT))).
	/// Returns "" or the refusal, which names the key (missing, unknown, wrong type or value); a refusal changes nothing. Until a
	/// successful call the fall rule does not run (setups without it, such as the golden trace, are unchanged).
	String configure_respawn(const Dictionary &p_packed);
	/// GDScript: `configure_laps(lap_count: int) -> String`. Between ticks only (Lap & Position O2). 1..MAX_LAP_COUNT; "" or
	/// the refusal naming `lap_count`. A kart finishes on the tick its max_lap reaches lap_count + 1. Until a successful call no
	/// kart finishes.
	String configure_laps(int64_t p_lap_count);

	// ---- Outputs (double-buffered; see the class doc) ----

	/// GDScript: `snapshots() -> PackedFloat32Array`. SNAP_STRIDE floats per slot of the last completed tick.
	PackedFloat32Array snapshots() const;
	/// GDScript: `progress() -> PackedFloat32Array`. PROG_STRIDE floats per slot of the last completed tick.
	PackedFloat32Array progress() const;
	/// GDScript: `lap_state() -> PackedInt32Array`. LAP_STRIDE ints per slot of the last completed tick: max_lap, finish_tick
	/// (-1 while racing), lap_start_tick (-1 on the grid). Double-buffered like `progress()` (Lap & Position 3.8, O11).
	PackedInt32Array lap_state() const;
	/// GDScript: `stage_usec() -> PackedFloat64Array`. STAGE_COUNT microsecond timers of the last completed tick.
	PackedFloat64Array stage_usec() const;
	/// GDScript: `event_headers() -> PackedInt32Array`. Full capacity; only the first `event_count()` rows are valid (the rest are zero).
	PackedInt32Array event_headers() const;
	/// GDScript: `event_payload() -> PackedFloat32Array`. Full capacity; rows index into it by their payload offset.
	PackedFloat32Array event_payload() const;
	/// GDScript: `event_count() -> int`. Event rows of the last completed tick.
	int64_t event_count() const;
	/// GDScript: `events_overflowed() -> bool`. True once an event was dropped for lack of capacity; stays set until the next
	/// `end_tick()` has closed a tick that dropped none.
	bool events_overflowed() const;
	/// GDScript: `snapshot_position(slot: int) -> Vector3`. One kart's value from the last completed tick, without reading the whole array.
	Vector3 snapshot_position(int64_t p_slot) const;
	/// GDScript: `snapshot_basis(slot: int) -> Basis`.
	Basis snapshot_basis(int64_t p_slot) const;
	/// GDScript: `snapshot_velocity(slot: int) -> Vector3`.
	Vector3 snapshot_velocity(int64_t p_slot) const;
	/// GDScript: `snapshot_speed(slot: int) -> float`.
	double snapshot_speed(int64_t p_slot) const;
	/// GDScript: `snapshot_flags(slot: int) -> int`. Bitmask of SNAP_FLAG_*.
	int64_t snapshot_flags(int64_t p_slot) const;
	/// GDScript: `progress_distance(slot: int) -> float`.
	double progress_distance(int64_t p_slot) const;
	/// GDScript: `progress_lap(slot: int) -> int`.
	int64_t progress_lap(int64_t p_slot) const;
	/// GDScript: `progress_rank(slot: int) -> int`.
	int64_t progress_rank(int64_t p_slot) const;

	// ---- Setup facts ----

	/// GDScript: `slot_count() -> int`.
	int64_t slot_count() const;
	/// GDScript: `slot_roles() -> PackedInt32Array`. A copy of the roles fixed at `create()`; there is no setter.
	PackedInt32Array slot_roles() const;
	/// GDScript: `local_slot_count() -> int`. Rows `step_drive` expects.
	int64_t local_slot_count() const;
	/// GDScript: `event_capacity() -> int`.
	int64_t event_capacity() const;
	/// GDScript: `consumer_count() -> int`. Number of per-consumer random generators.
	int64_t consumer_count() const;
	/// GDScript: `consumer_seed(consumer: int) -> int`. The seed consumer `consumer` was built with.
	int64_t consumer_seed(int64_t p_consumer) const;
	/// GDScript: `tick() -> int`. The tick passed to the last `begin_tick` (-1 before the first).
	int64_t tick() const;
	/// GDScript: `tick_time() -> float`. t = tick * SIM_DT of the last `begin_tick`.
	double tick_time() const;
	/// GDScript: `has_bodies() -> bool`. True when the setup carried the body keys (see `validate_packed`).
	bool has_bodies() const;
	/// GDScript: `slot_grounded(slot: int) -> bool`. The body's grounded flag after the last body step. Refuses a slot with no body.
	bool slot_grounded(int64_t p_slot) const;
	/// GDScript: `slot_surface_id(slot: int) -> int`. The body's surface id (majority of the last grounded hits). Refuses a slot with no body.
	int64_t slot_surface_id(int64_t p_slot) const;
	/// GDScript: `collision_usec() -> float`. Microseconds the last completed tick spent inside the CollisionQuery calls of
	/// `step_bodies` (a part of stage 4, reported on its own; story 012). 0 without bodies. It is measured with two clock reads
	/// per body step, which is inside the stage-4 time too.
	double collision_usec() const;

	// ---- Test seams (debug accessors; the production tick never calls them) ----

	/// All `debug_*` methods are bound only when the DLL is built with DEBUG_ENABLED (template_debug); the release DLL has none.
	/// Tests that use them skip themselves when `ClassDB.class_has_method` says they are absent. They are named only under tests/ and
	/// native/ (core_greps rule). Remove each counter with the story that fills its hook.
	/// GDScript: `debug_emit_event(slot: int, kind: int, payload: PackedFloat32Array) -> bool`. Inside a tick only: appends one event to
	/// the working event buffer through the same path the stages use. Returns false (event dropped, overflow flag set) at capacity.
	bool debug_emit_event(int64_t p_slot, int64_t p_kind, const PackedFloat32Array &p_payload);
	/// GDScript: `debug_write_progress(slot: int, field: int, value: float) -> void`. Inside a tick only: writes the working progress buffer.
	void debug_write_progress(int64_t p_slot, int64_t p_field, double p_value);
	/// GDScript: `debug_drive_rows(slot: int) -> int`. Driver rows delivered to the drive hook for this slot since create.
	int64_t debug_drive_rows(int64_t p_slot) const;
	/// GDScript: `debug_start_rows(slot: int) -> int`. Driver rows delivered to the start-logic hook (held slots) since create.
	int64_t debug_start_rows(int64_t p_slot) const;
	/// GDScript: `debug_integrated(slot: int) -> int`. Ticks this slot's body was integrated since create.
	int64_t debug_integrated(int64_t p_slot) const;
	/// GDScript: `debug_bot_decisions(slot: int) -> int`. Ticks the bot decision hook ran for this slot since create.
	int64_t debug_bot_decisions(int64_t p_slot) const;
	/// GDScript: `debug_progress_double(slot: int, field: int) -> float`. The progress state of record (a double) for one field.
	double debug_progress_double(int64_t p_slot, int64_t p_field) const;
	/// GDScript: `debug_published_index() -> int`. 0 or 1: which buffer of each output pair `snapshots()` etc. serve now.
	int64_t debug_published_index() const;
	/// GDScript: `debug_body(slot: int) -> KartBody`. The slot's body (null when it has none), for tests that read its event bits.
	/// Tests must not step, place or dispose it.
	Ref<KartBody> debug_body(int64_t p_slot) const;
	/// GDScript: `debug_course_progress(slot: int) -> CourseProgress`. Story 051: the slot's CourseProgress (null without a course
	/// or for a slot with none), for tests that read its lap state (max_lap, rejected_crossings, crossing_rejected). Tests must
	/// not pass it to CourseRuntime calls that change it.
	Ref<CourseProgress> debug_course_progress(int64_t p_slot) const;
	/// GDScript: `debug_drive(slot: int) -> DriveState`. The slot's drive state (null when it has none), for tests that read its
	/// intent. Tests must not drive, reset or dispose it.
	Ref<DriveState> debug_drive(int64_t p_slot) const;
	/// GDScript: `debug_set_contact_state(slot: int, position: Vector3, velocity: Vector3, speed: float, support_velocity: Vector3) -> void`.
	/// Between `set_remote` and `step_contact` only: overwrites the body's pre-contact position, velocity, speed and support
	/// velocity (story 022 contact tests: exact geometry and closing speeds). Refuses a slot with no body.
	void debug_set_contact_state(int64_t p_slot, const Vector3 &p_position, const Vector3 &p_velocity, double p_speed, const Vector3 &p_support_velocity);
	/// GDScript: `debug_set_remote_sample(slot: int, distance: float, pose_tick: int) -> void`. Between `set_remote` and
	/// `step_contact` only, for a remote slot: the stand-in for story 046's RemoteKartView sample. `distance` is the course
	/// distance at the drawn pose (the debug-cull key; ADR-0003 v6 section 7) and `pose_tick` the sampled record's tick (carried into
	/// the slot's bump events). Without it a remote slot's key is NaN (tested against every kart) and its pose tick is the
	/// current tick; `set_remote` resets both each tick.
	void debug_set_remote_sample(int64_t p_slot, double p_distance, int64_t p_pose_tick);
	/// GDScript: `debug_set_frozen(slot: int, frozen: bool) -> void`. Between ticks only: `KartBody.set_frozen` on the slot's
	/// body (ADR-0003 section 8; Fall and Respawn wires the real caller). Refuses a slot with no body.
	void debug_set_frozen(int64_t p_slot, bool p_frozen);
	/// GDScript: `debug_set_broadphase(enabled: bool) -> void`. true: the contact stage culls pairs by course distance (the
	/// window cull the shipped stage dropped on 2026-12-11, story 050: it missed touching karts at Castle's corners); false (the
	/// default): every pair is tested. Example: `sim.debug_set_broadphase(true)  # show what the old cull would miss`
	void debug_set_broadphase(bool p_enabled);
	/// GDScript: `debug_set_lap_length(length: float) -> void`. Lap length (m) the broadphase wraps at; 0 = no wrap (no course yet).
	void debug_set_lap_length(double p_length);
	/// GDScript: `debug_contact_window() -> float`. The window W_bp (m, GDD 4.17) the debug cull uses (`debug_set_broadphase`).
	double debug_contact_window() const;
	/// GDScript: `debug_contact_candidates() -> int`. Pairs the last contact stage tested (all captured pairs unless culled).
	int64_t debug_contact_candidates() const;
	/// GDScript: `debug_contact_hits() -> int`. Pairs the last contact stage found touching.
	int64_t debug_contact_hits() const;
	/// GDScript: `debug_contact_key(slot: int) -> float`. The course-distance key the last contact stage captured the slot with
	/// (the debug cull's key; NaN: unkeyed, or the slot was not captured). Story 050.
	double debug_contact_key(int64_t p_slot) const;
	/// GDScript: `debug_set_relocate_fails(fails: bool) -> void`. Story 050 (LP3): while true, every course relocate by search
	/// the sim makes (place, the progress retry, remote slots) reports failure, a stand-in for a pose where no sector is usable
	/// (unreachable on a valid course for a finite pose). Only the debug DLL honours it.
	/// Example:
	///     sim.debug_set_relocate_fails(true)
	///     sim.place(1, RaceMain.pose_packed(pose))  # slot 1 is now unkeyed (debug_contact_key NaN)
	void debug_set_relocate_fails(bool p_fails);
	/// GDScript: `debug_respawn_state(slot: int) -> PackedInt32Array`. Fall & Respawn state of a slot (story 051 part 2): state
	/// (0 ACTIVE, 1 FALLING, 2 SINKING), out_ticks, immunity_ticks, air_ticks, wrapped_respawn_pending, respawn_count, repeat_sink.
	PackedInt32Array debug_respawn_state(int64_t p_slot) const;
	/// GDScript: `debug_probe_rays(slot: int) -> Dictionary`. Story 070 (AC2; owner scope change 2026-12-13): the ground rays the
	/// slot's body cast in its last ray-casting step, read-only, exactly as KartBody::cast_rays cast them. Keys: "tick" (int, the
	/// body tick that step published), "fresh" (bool, that tick is the body's current tick: the last step cast these rays),
	/// "dir" (Vector3, -up at the cast), "max_dist" (float), "t" (float, the pose time passed to cast_ground), "origins"
	/// (PackedVector3Array, one per ground probe), "hit" (PackedByteArray, cast_ground's return), "valid" (PackedByteArray,
	/// the kart's use: a hit with a usable surface), "points" (PackedVector3Array, the first ray's hit point, zero without a hit), "retried" (PackedByteArray, 1 when the four ADR-0003 v7 retry casts ran), "used" (PackedVector3Array, the hit point the kart uses: the first ray's or the highest retry's, zero without a usable hit). Empty Dictionary for a
	/// slot with no body or before its first cast. Allocates: tests only. Never changes the simulation.
	/// Example (tests/ only):
	///     var rays: Dictionary = sim.debug_probe_rays(0)
	///     if rays.get("fresh", false): print(rays["origins"][0], rays["valid"][0])
	Dictionary debug_probe_rays(int64_t p_slot) const;

	RaceSim() = default;
	~RaceSim();

protected:
	/// Binds the factory pair, the constants, the stages and the accessors.
	static void _bind_methods();

private:
	/// Per-slot native state. Plain data: no heap, no engine objects.
	struct SlotState {
		Vector3 position;
		Basis basis;
		Vector3 velocity;
		float speed = 0.0f;
		/// The body's surface id and event bits as floats (SNAP_SURFACE and SNAP_EVENTS); 0 without a body.
		float surface = 0.0f;
		float events = 0.0f;
		/// The body's grounded and hop_airborne flags as 1.0 / 0.0 (SNAP_GROUNDED and SNAP_HOP_AIRBORNE, TD-024); 0 without a body.
		float grounded = 0.0f;
		float hop_airborne = 0.0f;
		bool teleported_pending = false;
		bool held = false;
		bool contact_eligible = false;
		/// A bump's speed loss ran in this tick's contact stage or from a received bump (SNAP_FLAG_BUMPED and EV_BUMPED, stories
		/// 022 and 023); cleared after the snapshot.
		bool bumped = false;
		/// Remote slots (story 023): the course distance sampled at the drawn pose (NaN until a sample is given: tested against
		/// every kart) and the sampled record's tick. Reset by `set_remote` each tick.
		double remote_key = 0.0;
		int64_t remote_pose_tick = 0;
		/// Remote slots (story 050, D4): the slot's CourseProgress follows the drawn pose (false: relocate it by full search at
		/// the next eligible sample) and the pose it was last stepped at.
		bool remote_tracked = false;
		Vector3 remote_prev_position;
		/// The debug-cull key the last contact stage captured this slot with (NaN: unkeyed or not captured). Story 050. Debug-only
		/// state: written by the contact stage (one double store) but read only by the debug seam `debug_contact_key`.
		double contact_key = 0.0;
		/// Story 050 (LP3): place() could not relocate the slot's CourseProgress by search, so its cursor is stale. While set,
		/// `broadphase_key` is NaN and `hook_progress_update` retries the search quietly; a successful search or
		/// `start_progress` clears it.
		bool progress_lost = false;
		/// Progress state of record (distance, lap, rank, flags), in doubles. `end_tick` projects it into the float progress buffer.
		double prog[dogworks::race::PROG_STRIDE] = {};
		/// Race start (story 050, Driving & Drift 3.1.9): armed by place(); `start_held` once a held tick's driver row reached
		/// the start logic; the accelerate state and the tick of its last rising edge (-1: never pressed). The first unheld drive
		/// row of an armed slot that was held decides the start level and calls DriveState::apply_start_native.
		bool start_armed = false;
		bool start_held = false;
		bool throttle_down = false;
		int64_t press_tick = -1;
		/// Distance (m) the body moved in its last step (CourseProgress `moved`).
		double moved = 0.0;
		/// Fall & Respawn (story 051 part 2; fall-and-respawn.md 3.1-3.6): state (FR_*), ticks left out of play, immunity ticks
		/// left, consecutive airborne off-course ticks, respawns so far, the fallback inputs and the wrapped-respawn label.
		int fr_state = 0;
		int64_t out_ticks = 0;
		int64_t immunity_ticks = 0;
		int64_t air_ticks = 0;
		int64_t respawn_count = 0;
		bool repeat_sink = false;
		bool gate_sink = false;
		bool wrapped_pending = false;
		/// Lap & Position (story 051 part 2): CourseProgress ran for this slot this tick (its per-tick edges are this tick's), the
		/// PROG_FLAG edges stage 7 raised before laps, and the lap_state() fields.
		bool progress_ran = false;
		int tick_flags = 0;
		int64_t max_lap = 0;
		int64_t finish_tick = -1;
		int64_t lap_start_tick = -1;
		int64_t drive_rows = 0;
		int64_t start_rows = 0;
		int64_t integrated = 0;
		int64_t bot_decisions = 0;
	};

	/// Writes one slot's snapshot row (SNAP_STRIDE floats). Tick field = `p_tick`. The drive fields (SNAP_BOOST, SNAP_SPIN,
	/// SNAP_STEER, SNAP_THROTTLE) are read from the slot's DriveState at the call (end_tick: after contact); 0 for a remote slot
	/// or a sim without bodies. SNAP_SINKING and SNAP_DRIFT_STATE are 0 (TD-024: no sink state, no drift packing yet). Per tick.
	void write_snapshot_row(float *p_row, int64_t p_slot, int64_t p_tick) const;
	/// Writes one snapshot row per slot into `p_out` (SNAP_STRIDE floats each). Tick field = `p_tick`. Per tick.
	void write_snapshots(float *p_out, int64_t p_tick) const;
	/// Projects the progress state of record (doubles) into `p_out` (PROG_STRIDE floats per slot). Per tick.
	void project_progress(float *p_out) const;
	/// Appends one event to the working buffer; false (and the overflow flag) when full. Per tick.
	bool emit_event(int64_t p_slot, int64_t p_kind, const float *p_payload, int p_count);
	/// Records the microseconds since `p_start_usec` of a stage into the scratch timers. Per tick.
	void record_stage(int p_stage, double p_start_usec);
	/// Empty hooks, one per system, named by the stories that fill them. Per tick.
	void hook_apply_event(int64_t p_slot, int64_t p_kind, const float *p_payload);
	void hook_drive(int64_t p_slot, const float *p_row);
	void hook_start_logic(int64_t p_slot, const float *p_row);
	void hook_bot_decision(int64_t p_slot);
	void hook_integrate_body(int64_t p_slot);
	/// Reads `p_row` (a KartBody::write_row result) into the slot's pose, velocity and speed. Per tick.
	void take_body_row(int64_t p_slot, const float *p_row);
	void hook_progress_update(int64_t p_slot);
	/// Story 050 (LP3): `CourseRuntime::relocate_search_quiet` on the slot's CourseProgress (no print: per-tick callers). False
	/// when no sector is usable at `p_position` (or `debug_set_relocate_fails(true)` on the debug DLL). Needs a course. Per tick.
	bool relocate_quiet(int64_t p_slot, const Vector3 &p_position);
	void hook_contact();
	/// Stage 6 (story 050, deviation D5): the debug-cull key of local or bot slot `p_slot` (shipped contact tests all pairs and
	/// ignores it, ADR-0003 v6). Without a course: PROG_DISTANCE (stories
	/// 022-023 behaviour). With a course: NaN (tested against every kart) when the slot has no CourseProgress or it is off course,
	/// because off course holds s and distance (ADR-0004 section 4) and a held key can sit far from the kart's real position;
	/// else PROG_DISTANCE. Per tick, allocation-free.
	double broadphase_key(int64_t p_slot) const;
	/// Stage 5 (story 050, D4): steps remote slot `p_slot`'s CourseProgress on its drawn pose and sets its `remote_key`
	/// (NaN when there is no course, the slot is not contact-eligible, the search fails or the progress is off course). Per
	/// tick, allocation-free.
	void remote_progress_update(int64_t p_slot, bool p_teleported);
	void hook_progress_items_hazards();
	/// Stage 7, story 051 (Course Data AC10, ADR-0004 section 5): with a course, writes each local and bot slot's PROG_LAP from
	/// its CourseProgress and ranks every slot with `rank_karts` (lap, then distance, ties to the lower slot; no finish yet)
	/// into PROG_RANK. Every tick, held slots included. Per tick, allocation-free (stack arrays of MAX_RANKED).
	void hook_laps_and_ranking();
	/// Stage 7, Fall & Respawn (story 051 part 2): immunity, the out-of-play timer and the respawn, then the fall trigger (F1).
	void hook_fall_and_respawn();
	/// Starts a fall: FROZEN with the F3 drop, timer N_delay, drive state cleared (fall-and-respawn.md 3.4).
	void start_fall(int64_t p_slot);
	/// Respawns at the safe gate's respawn (3.6): relocate, place, teleported, speed, immunity, PROG_FLAG_RESPAWNED.
	void respawn_slot(int64_t p_slot);
	/// Writes the lap_state() fields (LAP_STRIDE ints per slot) into `p_out`. Per tick.
	void write_lap_state(int32_t *p_out) const;
	/// Stage 7, ADR-0003 section 4 step 13 (story 019): copies the slot body's EV_TOOK_OFF / EV_LANDED bits and the landing
	/// payload (airtime, impact, hop_airborne) into the slot's DriveState through `take_air_events_native`. Called only with
	/// bodies, for every stepped slot (`slot_is_stepped`) before the hazard hook. The pad test (`take_pad_native`) is not wired
	/// yet: it waits for story 052 (pads placed on Castle) and GDD open decision D5 (where the pad duration lives). Per tick.
	void hook_air_events(int64_t p_slot);
	/// True when the slot's body steps this tick: not remote and not held (story 019 review LP2). Used by `step_bodies` and the
	/// stage 7 air event copy, so both always pick the same slots. Per tick.
	bool slot_is_stepped(int64_t p_slot) const;
	/// Removes this object from the registry and drops the buffers.
	void release_buffers();
	/// `create` steps (story 050 LP5 split; load time only, they allocate). `init_slots`: slot count, capacity, roles, role
	/// counts, seeds and one RandomNumberGenerator per seed. `init_buffers`: every output buffer sized and zero-filled.
	/// `build_bodies`: one KartBody and DriveState per local or bot slot, remote contact shapes (false when one cannot be
	/// built). `configure_contact`: the contact window and the self-crossing flag. `wire_course`: the shared CourseRuntime and a
	/// CourseProgress per body or remote slot (false when grid slot 0 is unusable).
	void init_slots(const Dictionary &p_packed);
	void init_buffers();
	bool build_bodies(const Dictionary &p_packed);
	void configure_contact(const Dictionary &p_packed);
	bool wire_course(const Dictionary &p_packed);

	bool built = false;
	bool registered = false;
	/// True when the setup carried bodies; `bodies`, `drives` and `query` are then filled (null entries for remote slots).
	bool with_bodies = false;
#ifdef DEBUG_ENABLED
	/// `debug_set_relocate_fails` (debug DLL only).
	bool debug_relocate_fails = false;
#endif
	/// Stages completed in the current tick: 0 between ticks, 1 after begin_tick ... 7 after the 7th stage.
	int phase = 0;
	int64_t slot_count_ = 0;
	int64_t local_count = 0;
	int64_t remote_count = 0;
	int64_t capacity = 0;
	int64_t current_tick = -1;
	double current_t = 0.0;
	int64_t hold_pending = 0;
	int64_t hold_active = 0;
	int64_t contact_mask = 0;
	/// Index of the buffer the last end_tick published; the working buffer is the other. Flips at each end_tick.
	int published = 1;

	std::vector<int32_t> roles;
	std::vector<SlotState> slots;
	std::vector<Ref<RandomNumberGenerator>> rngs;
	std::vector<int64_t> seeds;
	/// One per slot when `with_bodies`: null for a remote slot. Built at create(), never reallocated.
	std::vector<Ref<KartBody>> bodies;
	std::vector<Ref<DriveState>> drives;
	/// The setup's query, shared with the caller (RaceSim never disposes it).
	Ref<CollisionQuery> query;
	/// The setup's optional course (story 050): shared with the caller, never disposed here. One CourseProgress per body slot.
	Ref<CourseRuntime> course;
	std::vector<Ref<CourseProgress>> progress_states;
	bool mirrored = false;
	/// Fall & Respawn states (fall-and-respawn.md 3.1).
	static constexpr int FR_ACTIVE = 0;
	static constexpr int FR_FALLING = 1;
	static constexpr int FR_SINKING = 2;
	/// configure_respawn (story 051 part 2): false until configured (the rule does not run); durations in ticks (GDD F2).
	bool respawn_configured = false;
	double fall_depth = 0.0;
	double fall_floor_y = 0.0;
	double respawn_speed_frac = 0.0;
	int64_t fall_air_ticks = 0;
	int64_t fall_delay_ticks = 0;
	int64_t sink_ticks = 0;
	int64_t immunity_ticks_n = 0;
	/// configure_laps (story 051 part 2): 0 until configured (no finish).
	int64_t lap_count = 0;
	PackedInt32Array lap_buf[2];
	/// Records one driver row's accelerate edge into the slot's start state. Per tick.
	void track_start_input(int64_t p_slot, const float *p_row);
	/// Decides the start level of an armed slot at its first unheld drive row and applies it through its DriveState. Per tick.
	void decide_start(int64_t p_slot);
	/// Microseconds of CollisionQuery time this tick (scratch) and in the last completed tick (published by end_tick).
	double collision_scratch = 0.0;
	double collision_published = 0.0;

	PackedFloat32Array snap_buf[2];
	PackedFloat32Array prog_buf[2];
	PackedFloat64Array usec_buf[2];
	PackedInt32Array head_buf[2];
	PackedFloat32Array payload_buf[2];
	int64_t event_rows[2] = { 0, 0 };
	int64_t payload_used[2] = { 0, 0 };
	bool overflow_now = false;
	bool overflow_published = false;
	double usec_scratch[dogworks::race::STAGE_COUNT] = {};
	/// Contact shapes of the remote slots (story 023): the slot's VehicleStats.pack_native() when the setup gave one (only the
	/// bump_* values are read). Sized slot_count at create(); `remote_has_shape[s]` is 0 for a null entry (no contact).
	std::vector<dogworks::kart::VehicleParams> remote_shapes;
	std::vector<uint8_t> remote_has_shape;
	/// Kart-vs-kart contact (story 022), configured at create() when the setup has bodies.
	dogworks::kart::KartContactSolver contact;
};

} // namespace godot
