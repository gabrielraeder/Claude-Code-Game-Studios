class_name KartRegistry
extends RefCounted
## The race's kart slots (core-rebuild story 050; ADR-0001 section 6 "Determinism"). Owns the slot roles of one race (12 on a
## full grid), answers which slots this PC simulates, and derives one seeded random stream per consumer: the seed of
## consumer (slot, system) is hash([race_seed, slot, system_id]) (ADR-0001 section 6), computed here so one formula serves
## GDScript and the native RaceSim (`seeds()` is the setup's `seeds` array, consumer index = slot x SYSTEM_COUNT + system).
## Every iteration is in slot order. Pure data: no engine objects, no I/O.
## Example:
##     var roles := PackedInt32Array([RaceLayout.ROLE_LOCAL])
##     for i in 11:
##         roles.append(RaceLayout.ROLE_BOT)
##     var reg := KartRegistry.new(roles, race_seed)
##     setup["slot_roles"] = reg.roles(); setup["seeds"] = reg.seeds()
##     for slot in reg.slots_simulated_here(): ...

## Consumer systems that own a random stream per slot, in system-id order. Ids are part of the seed formula: append only.
const SYSTEMS: Array[StringName] = [&"bot", &"items"]
## Number of consumer systems per slot.
const SYSTEM_COUNT: int = 2
## `role()` of a slot outside 0..slot_count() - 1 (not a RaceLayout role).
const NO_ROLE: int = -1

var _roles: PackedInt32Array = PackedInt32Array()
var _race_seed: int = 0
var _rngs: Array[RandomNumberGenerator] = []


## `roles`: one RaceLayout.ROLE_* per slot (1..RaceLayout.MAX_SLOTS, and slot_count x SYSTEM_COUNT <= RaceLayout.MAX_SEEDS);
## `race_seed`: the host's 64-bit race seed. Check `problem()` before use.
func _init(roles: PackedInt32Array, race_seed: int) -> void:
	_roles = roles.duplicate()
	_race_seed = race_seed
	if roles_problem(roles).is_empty():
		for c in _roles.size() * SYSTEM_COUNT:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_of(_race_seed, c / SYSTEM_COUNT, c % SYSTEM_COUNT)
			_rngs.append(rng)


## "" when `roles` is a usable slot table, else one message.
static func roles_problem(roles: PackedInt32Array) -> String:
	if roles.size() < 1 or roles.size() > RaceLayout.MAX_SLOTS:
		return "KartRegistry: needs 1..%d slots, got %d" % [RaceLayout.MAX_SLOTS, roles.size()]
	if roles.size() * SYSTEM_COUNT > RaceLayout.MAX_SEEDS:
		return "KartRegistry: %d slots x %d systems exceed %d seeds" % [roles.size(), SYSTEM_COUNT, RaceLayout.MAX_SEEDS]
	for i in roles.size():
		if roles[i] < RaceLayout.ROLE_LOCAL or roles[i] > RaceLayout.ROLE_REMOTE:
			return "KartRegistry: slot %d has role %d" % [i, roles[i]]
	return ""


## "" when this registry is usable.
func problem() -> String:
	return roles_problem(_roles)


## The ADR-0001 section 6 seed of consumer (slot, system_id): hash([race_seed, slot, system_id]).
static func seed_of(race_seed: int, slot: int, system_id: int) -> int:
	return hash([race_seed, slot, system_id])


## Slots in the race.
func slot_count() -> int:
	return _roles.size()


## A copy of the slot roles (the RaceSim setup's `slot_roles`).
func roles() -> PackedInt32Array:
	return _roles.duplicate()


## The role of one slot; NO_ROLE (with an error) for a slot outside 0..slot_count() - 1.
## Example: `if reg.role(slot) == RaceLayout.ROLE_BOT: ...`
func role(slot: int) -> int:
	if slot < 0 or slot >= _roles.size():
		push_error("KartRegistry.role: slot %d is outside 0..%d" % [slot, _roles.size() - 1])
		return NO_ROLE
	return _roles[slot]


## The race seed.
func race_seed() -> int:
	return _race_seed


## Slots this PC simulates (local and bot), in slot order.
func slots_simulated_here() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in _roles.size():
		if _roles[i] != RaceLayout.ROLE_REMOTE:
			out.append(i)
	return out


## Slots with the given role, in slot order.
func slots_with_role(slot_role: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in _roles.size():
		if _roles[i] == slot_role:
			out.append(i)
	return out


## Bit i set for every slot this PC simulates (RaceSim.hold and mark_resynced masks).
func simulated_mask() -> int:
	var mask: int = 0
	for i in _roles.size():
		if _roles[i] != RaceLayout.ROLE_REMOTE:
			mask |= 1 << i
	return mask


## The RaceSim setup's `seeds`: slot_count x SYSTEM_COUNT seeds, consumer index = slot x SYSTEM_COUNT + system.
func seeds() -> PackedInt64Array:
	var out := PackedInt64Array()
	for c in _roles.size() * SYSTEM_COUNT:
		out.append(seed_of(_race_seed, c / SYSTEM_COUNT, c % SYSTEM_COUNT))
	return out


## Consumer index of (slot, system_id) in `seeds()`.
static func consumer_index(slot: int, system_id: int) -> int:
	return slot * SYSTEM_COUNT + system_id


## The GDScript stream of consumer (slot, system_id), seeded with seed_of. Null on an unusable registry, and null (with an
## error) for a slot outside 0..slot_count() - 1 or a system_id outside 0..SYSTEM_COUNT - 1, so no consumer can draw from
## another consumer's stream. Example: `var bot_rng := reg.rng(slot, KartRegistry.SYSTEMS.find(&"bot"))`
func rng(slot: int, system_id: int) -> RandomNumberGenerator:
	if slot < 0 or slot >= _roles.size() or system_id < 0 or system_id >= SYSTEM_COUNT:
		push_error("KartRegistry.rng: (slot %d, system %d) is outside %d slots x %d systems" % [slot, system_id, _roles.size(), SYSTEM_COUNT])
		return null
	var c: int = consumer_index(slot, system_id)
	return _rngs[c] if c < _rngs.size() else null
