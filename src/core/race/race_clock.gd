class_name RaceClock
extends RefCounted
## The race clock (core-rebuild story 050; ADR-0001 section 5 "Tick and clock" and Validation Criteria). The synced race time
## is authoritative: each `advance()` turns it into a target tick, floor(synced_race_time / SIM_DT), and the 60 Hz simulation
## follows that target with the ADR-0001 catch-up policy:
##   - behind: run up to `catch_up_ticks_max` ticks this call (NetConfig);
##   - still behind by more than `resync_ticks` after that catch-up (a long hitch): the local tick jumps to the target. The
##     skipped ticks are never simulated; the caller holds its own karts' state and marks them teleported
##     (`RaceSim.mark_resynced`);
##   - ahead of the target (the local clock runs fast): wait, zero ticks this call.
## Race time is monotonic (ADR-0001; story 045 note, decision D2 2026-12-10): a ClockSync snap can move the synced time
## backwards, so the target never goes below the highest target already seen. The clock holds that target until the synced
## time passes it again; the tick number never repeats and never decreases.
## Time inside a tick is tick x SIM_DT (`tick_time()`), never the continuous synced time; hazards and race timers evaluated
## at tick time therefore stay on the synced clock through a hitch.
## Pure logic: no engine time, no I/O. The composition root feeds it ClockSync's synced time.
## Example:
##     var clock := RaceClock.from_config(net_config)
##     clock.start(0)                       # the first tick to run is 0
##     var plan: int = clock.advance(sync.synced_session_time(Time.get_ticks_usec()) - race_start_time)
##     for i in plan: sim_tick(clock.first_tick() + i)
##     if clock.resynced(): sim.mark_resynced(registry.simulated_mask(), clock.local_tick() + 1)

## The fixed step (ADR-0001 section 5: one value, also held natively as DogworksCore.SIM_DT).
const SIM_DT: float = 1.0 / 60.0
## Tick value before the clock has run any tick.
const NO_TICK: int = -1

var _catch_up_ticks_max: int = 1
var _resync_ticks: int = 0
## Last tick the simulation ran (or jumped to): the next tick to run is _local_tick + 1.
var _local_tick: int = NO_TICK
## Highest target tick seen: the monotonic target.
var _max_target: int = NO_TICK
## First tick of the last advance() plan and its length.
var _first_tick: int = 0
var _planned: int = 0
var _resynced: bool = false
var _resync_count: int = 0
var _held_calls: int = 0
var _skipped_total: int = 0


## `catch_up_ticks_max` >= 1 and `resync_ticks` >= 0 (NetConfig values; out-of-range values are clamped to those minimums).
func _init(catch_up_ticks_max: int, resync_ticks: int) -> void:
	_catch_up_ticks_max = maxi(1, catch_up_ticks_max)
	_resync_ticks = maxi(0, resync_ticks)


## A clock with the NetConfig tuning (`catch_up_ticks_max`, `resync_ticks`). Example: `RaceClock.from_config(load(path))`.
static func from_config(cfg: NetConfig) -> RaceClock:
	return RaceClock.new(cfg.catch_up_ticks_max, cfg.resync_ticks)


## The raw target tick of a synced race time: floor(t / SIM_DT); NO_TICK before race time 0 or for a non-finite time.
static func target_of(synced_race_time: float) -> int:
	if not is_finite(synced_race_time) or synced_race_time < 0.0:
		return NO_TICK
	return int(floor(synced_race_time / SIM_DT))


## Sets the first tick to run (the tick of race time first_tick x SIM_DT). Resets every counter.
func start(first_tick: int) -> void:
	_local_tick = first_tick - 1
	_max_target = first_tick - 1
	_first_tick = first_tick
	_planned = 0
	_resynced = false
	_resync_count = 0
	_held_calls = 0
	_skipped_total = 0


## One physics-process call: returns how many ticks to run now, numbered first_tick() .. first_tick() + n - 1, and applies
## the resync jump after them when the clock is still too far behind. Example: `for i in clock.advance(t): tick(clock.first_tick() + i)`.
func advance(synced_race_time: float) -> int:
	var raw: int = target_of(synced_race_time)
	if raw < _max_target:
		# A backwards snap (or a time before the race): hold the highest target until synced time passes it again.
		_held_calls += 1
	_max_target = maxi(_max_target, raw)
	_first_tick = _local_tick + 1
	_resynced = false
	var behind: int = _max_target - _local_tick
	_planned = clampi(behind, 0, _catch_up_ticks_max)
	_local_tick += _planned
	if _max_target - _local_tick > _resync_ticks:
		_skipped_total += _max_target - _local_tick
		_local_tick = _max_target
		_resynced = true
		_resync_count += 1
	return _planned


## First tick of the last `advance()` plan.
func first_tick() -> int:
	return _first_tick


## Ticks the last `advance()` planned.
func planned() -> int:
	return _planned


## True when the last `advance()` jumped to the target after its catch-up (the caller marks its own karts teleported).
func resynced() -> bool:
	return _resynced


## Last tick run or jumped to (NO_TICK-like first_tick - 1 before any).
func local_tick() -> int:
	return _local_tick


## The monotonic target tick (the highest target seen).
func target_tick() -> int:
	return _max_target


## Simulation time of a tick: tick x SIM_DT (ADR-0001 section 5 "Time inside a tick").
static func tick_time(tick: int) -> float:
	return float(tick) * SIM_DT


## Resync jumps since start().
func resync_count() -> int:
	return _resync_count


## Ticks skipped by resync jumps since start() (never simulated).
func skipped_ticks() -> int:
	return _skipped_total


## advance() calls whose raw target was below the held target (backwards snaps held), since start().
func held_calls() -> int:
	return _held_calls
