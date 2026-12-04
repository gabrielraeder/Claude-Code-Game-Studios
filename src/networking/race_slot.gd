class_name RaceSlot
extends RefCounted
## One row of the [RaceConfig] slot table (ADR-0006 section 6; core-rebuild story 044). The slot table is the only
## source of ownership: the host maps `multiplayer.get_remote_sender_id()` to the slots that peer owns
## ([method RaceConfig.owner_of]). Plain data.
## [codeblock]
## var row: RaceSlot = RaceSlot.new()
## row.slot = 3; row.owner_peer = 1; row.is_bot = true     # the host owns bots
## cfg.slots.append(row)
## [/codeblock]

## RaceSim slot index, 0 to RaceLayout.MAX_SLOTS - 1; unique within one table.
var slot: int = 0
## Multiplayer peer id that owns this slot, 1 to 2^31 - 1 (1 is the host, which also owns every bot).
var owner_peer: int = 1
## Racer index, 0-255 (an index into the racer roster; the lobby story maps it).
var racer_id: int = 0
## Vehicle index, 0-255 (an index into the vehicle catalog; the lobby story maps it).
var vehicle_id: int = 0
## True for a bot (simulated by the host).
var is_bot: bool = false
