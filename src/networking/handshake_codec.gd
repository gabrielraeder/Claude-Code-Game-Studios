class_name HandshakeCodec
extends RefCounted
## The version handshake packet of the new core (ADR-0006 section 1; core-rebuild story 048). It keeps the frozen 8-byte
## layout of the frozen game's handshake: 4 ASCII bytes of magic (the game id), then the sender's protocol version as a
## little-endian s32. Longer packets are accepted, so later versions may append fields. [NetLink] sends it through
## SceneMultiplayer authentication before any RPC; the host answers with its own version and completes the handshake
## only on an exact match, so a VERSION 9 (frozen) peer and a VERSION 10 peer never exchange an RPC.
##
## Pure and static: no state, no allocation beyond the returned packet.
## [codeblock]
## smp.send_auth(1, HandshakeCodec.encode(SnapshotCodec.VERSION))
## var theirs: int = HandshakeCodec.decode(data)   # -1: not ours
## [/codeblock]

## Identifies this game, so another program talking to the port is refused as well. A protocol magic, not tuning.
const MAGIC: String = "DWKR"
## Bytes of the packet: the magic, then the version (s32 LE).
const SIZE: int = 8


## The handshake packet carrying version.
## [codeblock]
## var packet: PackedByteArray = HandshakeCodec.encode(SnapshotCodec.VERSION)
## [/codeblock]
static func encode(version: int) -> PackedByteArray:
	var out: PackedByteArray = MAGIC.to_ascii_buffer()
	out.resize(SIZE)
	out.encode_s32(MAGIC.length(), version)
	return out


## The version data carries, or -1 when it is not a handshake packet of this game (shorter than SIZE, or wrong magic).
## [codeblock]
## if HandshakeCodec.decode(data) != SnapshotCodec.VERSION: refuse()
## [/codeblock]
static func decode(data: PackedByteArray) -> int:
	if data.size() < SIZE:
		return -1
	if data.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:
		return -1
	return data.decode_s32(MAGIC.length())
