class_name NetConfig
extends Resource
## Network tuning data (story 002). Every number the sync design depends on lives here, not
## in code: send rate, view-delay bounds, extrapolation cap, clock sync, ranking debounce,
## start grid. The frozen game loads assets/data/net/net_config.tres and injects it into Main; the new core loads
## assets/data/core/net_config.tres, which adds the core rebuild fields at the end (story 047).

## UDP port the host listens on and clients join.
@export var port: int = 24680
## Racers in one race, humans plus bots.
@export var max_racers: int = 12
## Seconds a new connection has to pass the version handshake (NetHandshake) before it is
## dropped. Covers one round trip with a wide margin; an older build without the check is
## dropped after this long (KartWire.VERSION 8).
@export var auth_timeout: float = 3.0
## State updates per second sent for each kart a PC owns.
@export var send_hz: float = 30.0
## Lower bound of the adaptive view delay, seconds.
@export var view_delay_min: float = 0.05
## Upper bound of the adaptive view delay, seconds.
@export var view_delay_max: float = 0.35
## Smoothing (0..1 per snapshot) of the lateness average and deviation.
@export var view_delay_smoothing: float = 0.05
## Longest a remote kart is extrapolated past its newest snapshot, seconds.
@export var max_extrapolation: float = 0.25
## Snapshots kept per remote kart.
@export var snapshot_buffer_size: int = 40
## Seconds between ping messages a client sends to the host.
@export var ping_interval: float = 0.5
## Smoothing (0..1 per sample) of the round-trip time.
@export var rtt_smoothing: float = 0.2
## Clock error (seconds) above which the race clock is nudged towards the host's.
@export var clock_correct_threshold: float = 0.02
## Fraction of the clock error corrected per pong.
@export var clock_correct_rate: float = 0.15
## Seconds a kart must stay ahead before positions swap in the shown ranking.
@export var rank_debounce: float = 0.5
## Meters a kart must lead the one shown ahead of it (for the whole debounce time) before
## positions swap, so karts running side by side do not flip places on network noise.
@export var rank_pass_margin: float = 1.0
## Seconds the host waits for every client's racer and vehicle choice before starting without
## it (that client then gets the default racer and cart). Story 006.
@export var loadout_wait: float = 3.0
## Seconds the host waits after the last needed player joined before starting.
@export var start_delay: float = 1.5
## Bots the host adds when --bots is not given.
@export var default_bots: int = 2
## Meters between start grid rows (two karts per row).
@export var grid_row_spacing: float = 8.0
## Sideways offset of the two grid columns, meters.
@export var grid_lateral: float = 2.5
## Seconds a finished PC lingers (so others can finish) before a --quit-after-race exit.
@export var finish_linger: float = 3.0
## Hard cap on that linger, seconds.
@export var finish_timeout: float = 30.0
## Seconds between net log rows.
@export var log_interval: float = 1.0
## Paint colors for karts other than the local one, indexed by kart id.
@export var kart_colors: PackedColorArray = PackedColorArray()
## Bots push human karts with this fraction of their push strength (the user's notes:
## AIWeightMul 0.35), so a bot cannot shove a player around.
@export var bot_push_mult: float = 0.35
## Push-apart passes per tick after bumps (clusters of karts need more than one pass).
@export var contact_passes: int = 3

# --- Core rebuild fields (ADR-0006 Migration Plan step 3; core-rebuild story 047). Added additively: the frozen game
# (src/legacy/, assets/data/net/net_config.tres) never reads them; the new core loads assets/data/core/net_config.tres.

## Seconds a remote kart may run past its newest record (extrapolated) or be held on a record (before the oldest, or
## for a teleport) and still take part in contact; past it the drawn pose could bump falsely. 0.1 s is three lost sends
## at 30 Hz (ADR-0003 v4, ADR-0006 section 8; the HELD cap is the owner's decision of 2026-12-04).
@export var contact_extrapolation_max: float = 0.1
## Ping/pong samples ClockSync's minimum-RTT filter spans: 16, about 8 s at ping_interval 0.5 s (ADR-0006 section 7).
@export var clock_sample_window: int = 16
## Accepted clock samples a client needs before it may reply race_ready OK (ADR-0006 sections 6 and 7).
@export var clock_min_samples: int = 4
## Clock error, seconds, that ClockSync leaves alone (no slew).
@export var clock_deadband: float = 0.002
## Seconds of clock offset change per second of real time while slewing (a 50 ms error closes in 2.5 s). Must stay
## below 1, or race time could stand still or run backwards.
@export var clock_slew_rate: float = 0.02
## Clock error, seconds, above which ClockSync snaps the offset instead of slewing.
@export var clock_snap_threshold: float = 0.25
## Most sim ticks run in one physics frame while catching up with the target tick (ADR-0001 section 5).
@export var catch_up_ticks_max: int = 3
## Ticks still behind the target after catch-up at which the local tick jumps to the target (30 = 0.5 s; ADR-0001
## section 5).
@export var resync_ticks: int = 30
## Speed, m/s, above which a remote kart's move between two records with the same teleport epoch is logged as an
## unflagged_jump anomaly (NetMetrics; ADR-0006 section 9). Anomaly detection only, never gameplay: well above the top
## boosted speed (> 1.5 x).
@export var teleport_jump_speed: float = 120.0
## Seconds between two log lines of one NetMetrics anomaly kind; each line carries the count since the last one
## (ADR-0006 section 9).
@export var anomaly_log_interval: float = 1.0

# --- Race start and tick skew (ADR-0006 section 7 "Sync parameters"; owner decision 2026-12-05, core-rebuild story 048).
# Ranges are checked by validation_errors(); NetLink refuses to host or join with a config that fails it.

## Seconds the host waits for every client's race_ready reply before starting without the silent ones (sized by the
## track load time on the minimum PC, not measured). Valid range RACE_READY_TIMEOUT_MIN to RACE_READY_TIMEOUT_MAX.
@export var race_ready_timeout: float = 10.0
## Seconds from race_go to race time 0, so race_go reaches every client before the race starts. Must be at least
## RACE_EPOCH_LEAD_RTT_FACTOR x rtt_max + RACE_EPOCH_LEAD_MARGIN (see race_epoch_lead_valid).
@export var race_epoch_lead: float = 1.0
## Ticks a received record's or event's tick may differ from the host's target tick before the host drops it as an
## anomaly (ADR-0006 section 5 hard drops): 120 = 2 s, far beyond any real lateness. Valid range MAX_TICK_SKEW_MIN to
## MAX_TICK_SKEW_MAX.
@export var max_tick_skew: int = 120

## Valid range of race_ready_timeout, seconds (ADR-0006 section 7 safe range). A validation bound, not tuning.
const RACE_READY_TIMEOUT_MIN: float = 3.0
const RACE_READY_TIMEOUT_MAX: float = 60.0
## Valid range of max_tick_skew, ticks (ADR-0006 section 7 safe range). A validation bound, not tuning.
const MAX_TICK_SKEW_MIN: int = 30
const MAX_TICK_SKEW_MAX: int = 600
## race_epoch_lead >= RACE_EPOCH_LEAD_RTT_FACTOR x rtt_max + RACE_EPOCH_LEAD_MARGIN (ADR-0006 section 7). The ADR's rule.
const RACE_EPOCH_LEAD_RTT_FACTOR: float = 2.0
const RACE_EPOCH_LEAD_MARGIN: float = 0.2


## True when race_epoch_lead covers a round trip of rtt_max seconds: lead >= 2 x rtt_max + 0.2 (ADR-0006 section 7).
## [codeblock]
## if not cfg.race_epoch_lead_valid(metrics.rtt_max): push_warning("race_epoch_lead too short")
## [/codeblock]
func race_epoch_lead_valid(rtt_max: float) -> bool:
	return is_finite(race_epoch_lead) and is_finite(rtt_max) \
			and race_epoch_lead >= RACE_EPOCH_LEAD_RTT_FACTOR * rtt_max + RACE_EPOCH_LEAD_MARGIN


## One message per field of this story outside its valid range (empty when all are valid): race_ready_timeout,
## max_tick_skew, and race_epoch_lead against rtt_max seconds (0 before any round trip was measured).
## [codeblock]
## var errors: PackedStringArray = cfg.validation_errors(0.0)
## [/codeblock]
func validation_errors(rtt_max: float) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not is_finite(race_ready_timeout) or race_ready_timeout < RACE_READY_TIMEOUT_MIN \
			or race_ready_timeout > RACE_READY_TIMEOUT_MAX:
		out.append("race_ready_timeout %s outside %s-%s s" % [race_ready_timeout, RACE_READY_TIMEOUT_MIN,
				RACE_READY_TIMEOUT_MAX])
	if max_tick_skew < MAX_TICK_SKEW_MIN or max_tick_skew > MAX_TICK_SKEW_MAX:
		out.append("max_tick_skew %d outside %d-%d ticks" % [max_tick_skew, MAX_TICK_SKEW_MIN, MAX_TICK_SKEW_MAX])
	if not race_epoch_lead_valid(rtt_max):
		out.append("race_epoch_lead %s below 2 x rtt_max (%s) + %s s" % [race_epoch_lead, rtt_max,
				RACE_EPOCH_LEAD_MARGIN])
	return out
