class_name RaceConfig
extends RefCounted
## Race handshake config, protocol VERSION 10 (ADR-0006 section 6; core-rebuild story 044). The host sends it reliably
## on channel 0 before a race; each client loads the track package, checks it with [method check_package] and replies
## `race_ready(code)`. It carries the track identity (track_key, source_sha256, bake_key), the mirror flag, the race
## seed, laps, go_tick and the slot table, which is the only source of ownership ([method owner_of]).
##
## Wire layout, little-endian, exactly [method encoded_size] bytes (L = track_key length, n = slot count):
## [codeblock]
## 0 version u8, 1 L u8, 2 track_key (L ASCII bytes), 2+L source_sha256 (64 ASCII hex), 66+L bake_key (64 ASCII hex),
## 130+L mirror u8 (0/1), 131+L race_seed s64, 139+L laps u8, 140+L go_tick u32, 144+L n u8,
## 145+L n slot rows of 8 B: slot u8, owner_peer u32, racer_id u8, vehicle_id u8, is_bot u8 (0/1)
## [/codeblock]
## The largest config (L 255, 32 slots) is 656 B, under the ADR's 1 KB for control messages.
##
## Valid values (encode refuses, decode refuses): version 0-255 on encode and exactly `SnapshotCodec.VERSION` on decode;
## track_key 1-255 printable ASCII characters (0x20-0x7E); source_sha256 and bake_key 64 lowercase hex characters;
## laps 1-255; go_tick 0 to 2^32 - 1; race_seed any int; 0 to RaceLayout.MAX_SLOTS rows with unique slot
## 0 to MAX_SLOTS - 1, owner_peer 1 to 2^31 - 1 (exactly [constant HOST_PEER] for a bot), racer_id and vehicle_id 0-255.
##
## Allocation: encode and decode allocate (a control message, once per race); [method check_package] and
## [method owner_of] do not. Logging: never; a refusal (empty bytes, null) is the caller's to log.
## [codeblock]
## # host
## link.send_race_config(cfg.encode())                   # empty: an invalid field, fix the config
## # client
## var cfg: RaceConfig = RaceConfig.decode(bytes)        # null: wrong version or malformed, refuse
## var code: int = cfg.check_package(pkg != null, pkg.source_sha256 if pkg else "", pkg.bake_key if pkg else "")
## [/codeblock]

## `race_ready` codes (ADR-0006 section 6). 0-3 come from [method check_package]; 4 and 5 come from NetLink.
enum ReadyCode { OK = 0, TRACK_MISSING = 1, SOURCE_MISMATCH = 2, BAKE_MISMATCH = 3, CLOCK_NOT_SYNCED = 4,
		LOAD_FAILED = 5 }

## Length of source_sha256 and bake_key: SHA-256 as hex (ADR-0005 section 6).
const HASH_HEX_LENGTH: int = 64
## Bytes before the track_key text: version and its length.
const HEAD_SIZE: int = 2
## Bytes after the track_key text and before the slot rows: two hashes, mirror, seed, laps, go_tick, slot count.
const BODY_SIZE: int = 143
## Bytes per slot row.
const SLOT_ROW_SIZE: int = 8

## Field offsets after the track_key text (wire format, not tuning).
const OFF_SOURCE: int = 0
const OFF_BAKE: int = 64
const OFF_MIRROR: int = 128
const OFF_SEED: int = 129
const OFF_LAPS: int = 137
const OFF_GO_TICK: int = 138
const OFF_SLOT_COUNT: int = 142
## Field offsets inside a slot row.
const OFF_ROW_SLOT: int = 0
const OFF_ROW_OWNER: int = 1
const OFF_ROW_RACER: int = 5
const OFF_ROW_VEHICLE: int = 6
const OFF_ROW_BOT: int = 7

## Largest multiplayer peer id (peer ids are positive 32-bit signed ints).
const PEER_ID_MAX: int = 2147483647
## The host's peer id; the host owns every bot (ADR-0006 section 5).
const HOST_PEER: int = 1
## Printable ASCII range of track_key characters (space to tilde).
const ASCII_FIRST: int = 0x20
const ASCII_LAST: int = 0x7E
## Lowercase hex digit ranges of source_sha256 and bake_key: "0"-"9" and "a"-"f".
const HEX_DIGIT_FIRST: int = 0x30
const HEX_DIGIT_LAST: int = 0x39
const HEX_LETTER_FIRST: int = 0x61
const HEX_LETTER_LAST: int = 0x66

## Protocol version; must equal [constant SnapshotCodec.VERSION] for [method decode] to accept it.
var version: int = SnapshotCodec.VERSION
## Track package key (ADR-0006 section 6: the package path), printable ASCII, 1-255 characters.
var track_key: String = ""
## SHA-256 of the track's `.glb` bytes, 64 lowercase hex characters: the track's identity (ADR-0005 section 6).
var source_sha256: String = ""
## SHA-256 over the package's bake inputs, 64 lowercase hex characters (ADR-0005 section 6).
var bake_key: String = ""
## True to race the mirrored track (ADR-0001 section 7).
var mirror: bool = false
## Race seed, signed 64-bit (ADR-0001 section 6).
var race_seed: int = 0
## Laps to race, 1-255.
var laps: int = 1
## Tick at which racing starts (the countdown length from Race Flow), 0 to 2^32 - 1.
var go_tick: int = 0
## Slot table: the only source of ownership.
var slots: Array[RaceSlot] = []


## Wire size of a config whose track_key is [param track_key_length] bytes with [param slot_count] slot rows.
## [codeblock]
## RaceConfig.encoded_size(23, 12)   # 264
## [/codeblock]
static func encoded_size(track_key_length: int, slot_count: int) -> int:
	return HEAD_SIZE + track_key_length + BODY_SIZE + slot_count * SLOT_ROW_SIZE


## The `race_ready` code for a loaded package (ADR-0006 section 6): [enum ReadyCode] TRACK_MISSING when
## [param found] is false, else SOURCE_MISMATCH when [param pkg_source_sha256] is empty or differs (checked first, so a
## package that differs in both says "different track"), else BAKE_MISMATCH when [param pkg_bake_key] differs, else OK.
## An empty source hash never matches, so a config built with no hash cannot pass a package that has none either.
## Takes the package's identity fields, not a `TrackPackage`, which does not exist yet (ADR-0005 section 6).
## [codeblock]
## var code: int = cfg.check_package(pkg != null, pkg.source_sha256 if pkg else "", pkg.bake_key if pkg else "")
## [/codeblock]
func check_package(found: bool, pkg_source_sha256: String, pkg_bake_key: String) -> int:
	if not found:
		return ReadyCode.TRACK_MISSING
	if pkg_source_sha256.is_empty() or pkg_source_sha256 != source_sha256:
		return ReadyCode.SOURCE_MISMATCH
	if pkg_bake_key != bake_key:
		return ReadyCode.BAKE_MISMATCH
	return ReadyCode.OK


## The owner_peer of [param slot] in the slot table, or -1 when no row holds it (never 0, which `rpc_id` reads as
## "everyone").
## [codeblock]
## if cfg.owner_of(NetEventCodec.owner_slot(bytes)) != multiplayer.get_remote_sender_id():
##     metrics.anomaly(&"event_ownership")
## [/codeblock]
func owner_of(slot: int) -> int:
	for row: RaceSlot in slots:
		if row.slot == slot:
			return row.owner_peer
	return -1


## The wire bytes of this config, or an empty array when a field is outside its valid values (see the class doc).
## [codeblock]
## var bytes: PackedByteArray = cfg.encode()
## [/codeblock]
func encode() -> PackedByteArray:
	if not _fields_valid():
		return PackedByteArray()
	var key: int = track_key.length()
	var out: PackedByteArray = PackedByteArray()
	out.resize(encoded_size(key, slots.size()))
	out.encode_u8(0, version)
	out.encode_u8(1, key)
	_put_ascii(out, HEAD_SIZE, track_key)
	_write_body(out, HEAD_SIZE + key)
	_write_slots(out, HEAD_SIZE + key + BODY_SIZE)
	return out


## A config decoded from [param bytes], or null when the version byte is not `SnapshotCodec.VERSION`, the length is not
## exactly [method encoded_size], or any field is outside its valid values (see the class doc). Never logs.
## [codeblock]
## var cfg: RaceConfig = RaceConfig.decode(bytes)
## if cfg == null:
##     show_refusal("bad race config")
## [/codeblock]
static func decode(bytes: PackedByteArray) -> RaceConfig:
	var key: int = _read_layout(bytes)
	if key < 0:
		return null
	var cfg: RaceConfig = RaceConfig.new()
	if not cfg._read_body(bytes, key):
		return null
	if not cfg._read_slots(bytes, HEAD_SIZE + key + BODY_SIZE, bytes.decode_u8(HEAD_SIZE + key + OFF_SLOT_COUNT)):
		return null
	return cfg


## True when every field is inside its valid values (see the class doc).
func _fields_valid() -> bool:
	if version < 0 or version > SnapshotCodec.U8_MAX or not _is_valid_track_key(track_key):
		return false
	if not _is_valid_hash(source_sha256) or not _is_valid_hash(bake_key):
		return false
	if laps < 1 or laps > SnapshotCodec.U8_MAX or go_tick < 0 or go_tick > SnapshotCodec.U32_MAX:
		return false
	if slots.size() > RaceLayout.MAX_SLOTS:
		return false
	var seen: int = 0
	for row: RaceSlot in slots:
		if row == null or not _is_valid_row(row.slot, row.owner_peer, row.racer_id, row.vehicle_id, row.is_bot, seen):
			return false
		seen |= 1 << row.slot
	return true


## Writes the fields between the track_key text and the slot rows, from [param at].
func _write_body(out: PackedByteArray, at: int) -> void:
	_put_ascii(out, at + OFF_SOURCE, source_sha256)
	_put_ascii(out, at + OFF_BAKE, bake_key)
	out.encode_u8(at + OFF_MIRROR, 1 if mirror else 0)
	out.encode_s64(at + OFF_SEED, race_seed)
	out.encode_u8(at + OFF_LAPS, laps)
	out.encode_u32(at + OFF_GO_TICK, go_tick)
	out.encode_u8(at + OFF_SLOT_COUNT, slots.size())


## Writes the slot rows from [param at].
func _write_slots(out: PackedByteArray, at: int) -> void:
	for row: RaceSlot in slots:
		out.encode_u8(at + OFF_ROW_SLOT, row.slot)
		out.encode_u32(at + OFF_ROW_OWNER, row.owner_peer)
		out.encode_u8(at + OFF_ROW_RACER, row.racer_id)
		out.encode_u8(at + OFF_ROW_VEHICLE, row.vehicle_id)
		out.encode_u8(at + OFF_ROW_BOT, 1 if row.is_bot else 0)
		at += SLOT_ROW_SIZE


## The track_key length of [param bytes], or -1 when the version byte is wrong, the key is empty, the slot count is
## over RaceLayout.MAX_SLOTS or the length is not exactly [method encoded_size].
static func _read_layout(bytes: PackedByteArray) -> int:
	if bytes.size() < HEAD_SIZE or bytes.decode_u8(0) != (SnapshotCodec.VERSION & SnapshotCodec.U8_MAX):
		return -1
	var key: int = bytes.decode_u8(1)
	if key < 1 or bytes.size() < encoded_size(key, 0):
		return -1
	var count: int = bytes.decode_u8(HEAD_SIZE + key + OFF_SLOT_COUNT)
	if count > RaceLayout.MAX_SLOTS or bytes.size() != encoded_size(key, count):
		return -1
	return key


## Reads version, track_key and the body fields of a layout-checked [param bytes]; false on an out-of-range byte.
func _read_body(bytes: PackedByteArray, key: int) -> bool:
	var at: int = HEAD_SIZE + key
	if not _bytes_in_range(bytes, HEAD_SIZE, key, ASCII_FIRST, ASCII_LAST):
		return false
	if not _bytes_are_hex(bytes, at + OFF_SOURCE) or not _bytes_are_hex(bytes, at + OFF_BAKE):
		return false
	var mirror_byte: int = bytes.decode_u8(at + OFF_MIRROR)
	var laps_byte: int = bytes.decode_u8(at + OFF_LAPS)
	if mirror_byte > 1 or laps_byte < 1:
		return false
	version = bytes.decode_u8(0)
	track_key = bytes.slice(HEAD_SIZE, at).get_string_from_ascii()
	source_sha256 = bytes.slice(at + OFF_SOURCE, at + OFF_SOURCE + HASH_HEX_LENGTH).get_string_from_ascii()
	bake_key = bytes.slice(at + OFF_BAKE, at + OFF_BAKE + HASH_HEX_LENGTH).get_string_from_ascii()
	mirror = mirror_byte == 1
	race_seed = bytes.decode_s64(at + OFF_SEED)
	laps = laps_byte
	go_tick = bytes.decode_u32(at + OFF_GO_TICK)
	return true


## Reads [param count] slot rows from [param at] into [member slots]; false on an invalid row.
func _read_slots(bytes: PackedByteArray, at: int, count: int) -> bool:
	var seen: int = 0
	for _i: int in count:
		var row: RaceSlot = RaceSlot.new()
		row.slot = bytes.decode_u8(at + OFF_ROW_SLOT)
		row.owner_peer = bytes.decode_u32(at + OFF_ROW_OWNER)
		row.racer_id = bytes.decode_u8(at + OFF_ROW_RACER)
		row.vehicle_id = bytes.decode_u8(at + OFF_ROW_VEHICLE)
		var bot_byte: int = bytes.decode_u8(at + OFF_ROW_BOT)
		row.is_bot = bot_byte == 1
		if bot_byte > 1 or not _is_valid_row(row.slot, row.owner_peer, row.racer_id, row.vehicle_id, row.is_bot, seen):
			return false
		seen |= 1 << row.slot
		slots.append(row)
		at += SLOT_ROW_SIZE
	return true


## A slot row is valid when its slot is 0 to MAX_SLOTS - 1 and not in [param seen] (a bitmask of slots already in the
## table), its owner is a peer id ([constant HOST_PEER] for a bot) and its racer and vehicle ids fit a byte.
static func _is_valid_row(slot: int, owner_peer: int, racer_id: int, vehicle_id: int, is_bot: bool, seen: int) -> bool:
	if slot < 0 or slot >= RaceLayout.MAX_SLOTS or (seen & (1 << slot)) != 0:
		return false
	if owner_peer < 1 or owner_peer > PEER_ID_MAX or (is_bot and owner_peer != HOST_PEER):
		return false
	return racer_id >= 0 and racer_id <= SnapshotCodec.U8_MAX and vehicle_id >= 0 and vehicle_id <= SnapshotCodec.U8_MAX


static func _is_valid_track_key(s: String) -> bool:
	if s.length() < 1 or s.length() > SnapshotCodec.U8_MAX:
		return false
	for i: int in s.length():
		var c: int = s.unicode_at(i)
		if c < ASCII_FIRST or c > ASCII_LAST:
			return false
	return true


static func _is_valid_hash(s: String) -> bool:
	if s.length() != HASH_HEX_LENGTH:
		return false
	for i: int in HASH_HEX_LENGTH:
		if not _is_hex_code(s.unicode_at(i)):
			return false
	return true


## Lowercase hex digit: 0-9 or a-f.
static func _is_hex_code(c: int) -> bool:
	return (c >= HEX_DIGIT_FIRST and c <= HEX_DIGIT_LAST) or (c >= HEX_LETTER_FIRST and c <= HEX_LETTER_LAST)


static func _bytes_in_range(bytes: PackedByteArray, offset: int, length: int, lo: int, hi: int) -> bool:
	for i: int in length:
		var c: int = bytes.decode_u8(offset + i)
		if c < lo or c > hi:
			return false
	return true


static func _bytes_are_hex(bytes: PackedByteArray, offset: int) -> bool:
	for i: int in HASH_HEX_LENGTH:
		if not _is_hex_code(bytes.decode_u8(offset + i)):
			return false
	return true


## Writes the characters of [param s] (already checked as ASCII) as bytes from [param offset].
static func _put_ascii(out: PackedByteArray, offset: int, s: String) -> void:
	for i: int in s.length():
		out.encode_u8(offset + i, s.unicode_at(i))
