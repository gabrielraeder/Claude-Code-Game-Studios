class_name ItemPickupRoll
extends RefCounted
## The odds roll at item-box pickup (core-rebuild story 053). ADR-0007 section 1 "Items, the split": native code owns
## item use, effects and items in flight; GDScript keeps the odds roll, which the host runs after `end_tick` for each
## box take and sends to the sim as a `pickup` event (and to every PC as a BOX_TAKEN, [NetEventCodec]).
##
## Determinism: each roll seeds its own RandomNumberGenerator from the race seed, the box index and the number of rolls
## made so far in the race ([method roll_seed]), so a replay with the same race seed and the same takes in the same
## order gives the same items. Only the host rolls; the result travels on the wire, so other PCs never roll.
## The odds table and its row per place are [ItemSet] data (`assets/data/items/item_set.tres`); nothing here is tuning.
## [codeblock]
## var odds: ItemPickupRoll = ItemPickupRoll.new(item_set, race_config.seed)   # once per race
## var item: int = odds.roll(box, place)     # host, for a take whose kart holds no item
## [/codeblock]

## Roll result when there is nothing to roll from (no [ItemSet], or no odds rows).
const NO_ITEM: int = -1

var _items: ItemSet
var _race_seed: int = 0
var _takes: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## [param items] is the race's item data; [param race_seed] the race config seed (ADR-0006 section 6).
func _init(items: ItemSet, race_seed: int) -> void:
	_items = items
	_race_seed = race_seed


## Rolls made this race. Each [method roll] adds one; a take that breaks a box for nothing (the kart held an item)
## does not roll and does not count.
func take_count() -> int:
	return _takes


## Rolls the item for a take of [param box] by a kart in [param place] (1-based; a place past the last odds row uses
## the last row, [method ItemSet.roll]). Returns the [member ItemSet.items] index, or [constant NO_ITEM] (after an
## error) when there is no item data.
func roll(box: int, place: int) -> int:
	if _items == null or _items.odds.is_empty() or _items.items.is_empty():
		push_error("ItemPickupRoll.roll: no ItemSet odds to roll from")
		return NO_ITEM
	_rng.seed = roll_seed(_race_seed, box, _takes)
	_takes += 1
	return _items.roll(place, _rng)


## The RandomNumberGenerator seed of the roll for [param box] when [param take] rolls came before it in a race with
## [param race_seed]. A pure function of its three arguments.
static func roll_seed(race_seed: int, box: int, take: int) -> int:
	return hash([race_seed, box, take])
