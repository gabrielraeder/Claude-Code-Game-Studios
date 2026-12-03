class_name VehicleStats
extends Resource
## Handling data for one vehicle type (one .tres per vehicle, see assets/data/vehicles/).
##
## Implements design/game-brief.md, Features item 1 (driving and 3-tier drift boost).
## A new vehicle (for example the war-bike) is a new resource file with different
## numbers; no code change is needed. Defaults here only make a freshly created
## resource usable; the shipped values live in the .tres files.

@export var display_name: String = "Vehicle"
## Short id used by --vehicle= and VehicleSet.index_of ("cart", "bike").
@export var vehicle_id: StringName = &"cart"

@export_group("Speed")
## Top speed in m/s without a boost.
@export var max_speed: float = 26.0
## Acceleration in m/s^2 while the throttle is held.
@export var accel: float = 14.0
## Braking deceleration in m/s^2 while moving forward.
@export var brake: float = 32.0
## Top reverse speed in m/s (positive number).
@export var reverse_max: float = 8.0
## Deceleration in m/s^2 when neither throttle nor brake is held.
@export var coast_drag: float = 5.0
## Fraction of accel used as reverse acceleration when braking from a stop.
@export var reverse_accel_frac: float = 0.6
## Deceleration in m/s^2 that eases speed back down to the cap when above it.
@export var overspeed_decel: float = 18.0

@export_group("Steering")
## Yaw rate in rad/s at full steer, below the top speed.
@export var turn_rate: float = 2.3
## Speed in m/s at which steering reaches full effect (below it steering is scaled down).
@export var full_steer_speed: float = 6.0
## Fraction of steering lost at top speed (0 = none).
@export var high_speed_steer_damp: float = 0.3
## How fast velocity snaps to the heading while not drifting (1/s).
@export var grip: float = 9.0

@export_group("Drift")
## Grip while drifting (1/s). Lower slides more.
@export var drift_grip: float = 2.2
## Minimum speed in m/s needed to start a drift.
@export var drift_min_speed: float = 12.0
## Steering magnitude (0..1) needed to start a drift.
@export var drift_start_steer: float = 0.3
## The drift ends when speed falls under drift_min_speed times this.
@export var drift_end_speed_frac: float = 0.7
## Yaw rate in rad/s a drift always turns at, in the drift direction.
@export var drift_yaw_base: float = 1.25
## Steering into the turn adds this much yaw rate, steering out removes it.
@export var drift_yaw_range: float = 0.85
## Extra charge speed when steering into the drift (tighter charges faster).
@export var drift_charge_steer_bonus: float = 0.6
## Seconds of (charge) time to reach tier 1, 2 and 3.
@export var drift_tier_times: PackedFloat32Array = PackedFloat32Array([0.9, 1.9, 3.0])
## Boost seconds paid on release; index 0 is "no tier", then tier 1, 2, 3.
@export var drift_boost_times: PackedFloat32Array = PackedFloat32Array([0.0, 0.7, 1.1, 1.6])

@export_group("Boost")
## While boosting the speed cap is max_speed times this.
@export var boost_speed_mult: float = 1.35
## While boosting, acceleration is accel times this.
@export var boost_accel_mult: float = 3.0

@export_group("Start")
## Seconds of the 3-2-1 countdown before GO.
@export var start_countdown_time: float = 3.0
## Accelerate last pressed this many seconds or less before GO = perfect start (level 3).
@export var start_perfect_window: float = 0.15
## ... good start (level 2).
@export var start_good_window: float = 0.35
## ... ok start (level 1). Pressed (and held) earlier than this = stall.
@export var start_ok_window: float = 0.6
## Seconds the throttle is dead after a too-early start.
@export var start_stall_time: float = 1.0
## Start boost seconds by level; index 0 is "no boost", then levels 1, 2, 3.
@export var start_boost_times: PackedFloat32Array = PackedFloat32Array([0.0, 1.4, 1.7, 2.0])
## Seconds the GO! and start result messages stay on screen.
@export var start_message_time: float = 1.5

@export_group("Collision")
## Seconds the vehicle spins out and cannot be driven after a hit.
@export var spin_time: float = 1.1
## Speed decay rate (1/s) while spinning.
@export var spin_drag: float = 2.5
## Collision radius in meters.
@export var radius: float = 1.0
## Wall knock-back: the velocity component into the wall is reversed times this (1 = dead stop, 2 = perfect bounce).
@export var bump_knockback: float = 1.4
## Kart body for kart-to-kart contact: a capsule along the heading. Half the distance
## between its two end-circle centers, in meters (body length = 2 * (half_length + radius)).
@export var bump_half_length: float = 0.5
## Radius of the body capsule, in meters (body width = 2 * radius).
@export var bump_radius: float = 0.85
## Kart-to-kart push strength (the user's notes, weight classes: light 0.5, medium 1.0,
## heavy 1.5). When two karts overlap, each is pushed out in proportion to the OTHER's push.
@export var bump_push_mult: float = 1.5
## Fraction of speed lost in a full-strength kart bump (notes: light 0.9, medium 0.5, heavy 0.1).
@export var bump_speed_loss: float = 0.1
## Closing speed (m/s) at which a kart bump costs the full bump_speed_loss; slower bumps cost less.
@export var bump_full_impact_speed: float = 10.0
## Bounciness of kart bumps: 0 = karts just stop closing, 1 = they bounce apart fully.
@export var bump_restitution: float = 0.4
## How fast a bump knock fades (1/s). Knock distance is about impulse / decay.
@export var bump_knock_decay: float = 6.0
## Most knock (m/s) a kart can carry; several bumps at once in a pile-up add up to this.
@export var bump_knock_max: float = 16.0
## Seconds before another kart bump can cost speed again.
@export var bump_cooldown: float = 0.3
## Seconds before another wall impact can cost speed.
@export var wall_hit_cooldown: float = 0.5
## Speed lost per second (fraction) while touching a wall, before the scrape multiplier.
@export var wall_friction_drag: float = 0.8
## Angle of incidence (degrees, 0 = parallel to the wall) range of a scrape.
@export var wall_scrape_min_angle: float = 10.0
@export var wall_scrape_max_angle: float = 40.0
## Wall friction multiplier while scraping.
@export var wall_scrape_friction_mult: float = 0.45
## From this angle up a contact is an impact; below it (and above the scrape minimum) a scrape.
## The scrape multiplier fades back to 1 between this angle and wall_scrape_max_angle.
@export var wall_impact_threshold_angle: float = 25.0
## Impact angle range (degrees); the speed loss scales from 0 at the min to the max loss at the max.
@export var wall_impact_min_angle: float = 15.0
@export var wall_impact_max_angle: float = 85.0
## Largest share of speed an impact removes (at wall_impact_max_angle).
@export var wall_impact_max_speed_loss: float = 0.6
## Seconds the kart slides (low grip) after an impact.
@export var wall_impact_slide_time: float = 0.25
## Grip (1/s) during that slide.
@export var wall_slide_grip: float = 2.2
## The wall turns the kart back toward the track at this rate range (degrees/s), by angle.
@export var wall_turnback_min_rate: float = 30.0
@export var wall_turnback_max_rate: float = 90.0
## Light / medium / heavy hit-slowdown profiles (index 0, 1, 2).
@export var hit_slowdown_profiles: Array[HitSlowdownProfile] = []
## Seconds of immunity after a hit (applied by the item system in story 004).
@export var hit_immunity_time: float = 0.6

@export_group("Surface (story 008)")
## Stiffness (1/s^2) of the suspension that makes the kart's height follow the road surface.
## Natural frequency is sqrt(this): 900 = 4.8 Hz, so crests and dips are followed in about 0.1 s.
@export var ride_spring: float = 900.0
## Damping (1/s) of that suspension; 2*sqrt(ride_spring) = 60 is critical, lower overshoots a little.
@export var ride_damping: float = 42.0
## Largest vertical speed (m/s) the road surface may have for the suspension feed-forward; a
## bigger jump (a road switch at a junction) is treated as a step, not a climb.
@export var ride_max_target_speed: float = 30.0
## Most the kart may float above the surface while grounded (meters): bounds the overshoot over a crest.
@export var ride_max_gap: float = 0.3
## Gravity along the slope in m/s^2 per unit sine of the slope angle: uphill slows, downhill
## speeds up the kart. Real gravity is 9.8; the genre barely uses it, so the default is tiny
## (0.15 m/s^2 on a 6-degree slope against an acceleration of ~15). 0 = slopes never change speed.
@export var slope_gravity: float = 1.5
## Extra grip on a banked road: grip is multiplied by 1 + this * |sin(bank)|. A bank never slides
## the kart sideways; this only helps it hold a line. 0 = none.
@export var bank_grip_gain: float = 0.0

@export_group("Air (story 008)")
## Gravity in m/s^2 while the kart is in the air (arcade: about twice real gravity, so jumps are
## short and snappy).
@export var air_gravity: float = 20.0
## The kart leaves the ground when the surface under it drops away by more than this (meters) in
## one tick: a ramp lip or a ledge. Must be above ride_max_gap (crests are followed, not jumped).
@export var air_takeoff_gap: float = 0.45
## Air control (the user's notes 01-veiculos-e-fisica.md 3.8, "aftertouch"): the yaw rate in
## the air moves toward steer * air_yaw_max at this rate (rad/s^2) ...
@export var air_yaw_accel: float = 3.0
## ... and never exceeds this (rad/s; notes: 1.5).
@export var air_yaw_max: float = 1.5
## Trick jump: pressing drift (the hop) this many seconds or less before leaving a ramp lip pays
## a boost on landing.
@export var trick_window: float = 0.3
## Boost seconds a trick jump pays on landing (like a tier 1 drift).
@export var trick_boost_time: float = 0.7
## A trick only pays when the kart was in the air at least this long (seconds).
@export var trick_min_airtime: float = 0.25
## Karts whose heights differ by more than this (meters) never touch (one on a bridge, one under
## it, or one flying over another).
@export var bump_max_height_diff: float = 1.2

@export_group("Body and ground (story 009)")
## Kart-local points (x right, y 0 = the ride point, z back) the ground rays are cast from: 2 to 4
## of them (ADR-0002 ray budget). The default is the four wheel points of the armored cart, taken from
## the wheel placement of its own VehicleVisualStats (0.75 m either side, 0.7 m front, 0.75 m rear);
## a vehicle with one wheel per axle (wheel_offset_x 0, the bike) uses 2 points on the centre line,
## taken from its own wheel_front_z and wheel_rear_z. design/gdd/kart-physics.md section 3.2.
@export var ground_probe_points: PackedVector3Array = PackedVector3Array([
	Vector3(-0.75, 0.0, -0.7), Vector3(0.75, 0.0, -0.7), Vector3(-0.75, 0.0, 0.75), Vector3(0.75, 0.0, 0.75)])
## How far above a probe point (meters) its ray starts. Also the largest step-up the kart climbs;
## it must equal the value track_check enforces (ADR-0003 section 5, step-up contract).
@export_range(0.0, 5.0, 0.01, "or_greater") var probe_lift: float = 0.5
## Extra ray reach (meters) below the ride height, so the kart stays glued over small dips. >= 0.
@export_range(0.0, 5.0, 0.01, "or_greater") var ride_snap_margin: float = 0.3
## Height (meters) above the ride point of the wall sweep sphere's centre. The GDD default is the
## vehicle's own radius, so a vehicle sets it equal to its radius (this default is the cart's).
@export_range(0.01, 5.0, 0.01, "or_greater") var sweep_center_height: float = 1.0
## How fast the up direction follows the ground normal while grounded (1/s; the per-tick fraction is
## about this times the tick length, so above 60 it is almost 1).
@export_range(0.01, 60.0, 0.01, "or_greater") var up_smoothing: float = 14.0
## The same in the air (1/s): how fast the up direction relaxes toward the world up.
@export_range(0.01, 60.0, 0.01, "or_greater") var air_up_smoothing: float = 5.0
## Upward speed (m/s) of the physical hop. 0.0 = the hop is a visual animation only, which is the
## setting through parity (design/gdd/driving-and-drift.md D2; a physical hop is the owner's call).
@export_range(0.0, 20.0, 0.01, "or_greater") var hop_speed: float = 0.0

@export_group("Look")
## Body paint color.
@export var paint_color: Color = Color(0.95, 0.2, 0.2)
## Spark colors while drifting: index 0 before tier 1, then tiers 1, 2, 3.
@export var spark_colors: PackedColorArray = PackedColorArray([
	Color(1, 1, 1, 0.6), Color(0.3, 0.7, 1.0), Color(1.0, 0.6, 0.1), Color(0.8, 0.3, 1.0)])

@export_group("Visual")
## Presentation numbers (model, drift pose, lean, flame, sparks, chase camera).
@export var visual: VehicleVisualStats = VehicleVisualStats.new()


## Schema version of pack_native(); the native KartDataCheck asserts the same number
## (KartDataCheck.VEHICLE_SCHEMA_VERSION). A format number, not tuning.
const NATIVE_SCHEMA_VERSION: int = 1
## Fewest and most ground probe points (ADR-0002: at most 4 rays per kart; GDD: 2 to 4). Format limits.
const MIN_PROBE_POINTS: int = 2
const MAX_PROBE_POINTS: int = 4
## Floats per hit slowdown profile row in pack_native(): duration, min_speed_frac, decel_frac.
const HIT_PROFILE_STRIDE: int = 3
## Exactly this many hit slowdown profiles (light, medium, heavy: index 0, 1, 2; Driving and Drift GDD 3.2).
## Mirrored as KartDataCheck.HIT_PROFILE_COUNT. A format number, not tuning.
const HIT_PROFILE_COUNT: int = 3
## Exactly this many drift tiers: drift_tier_times has this many entries and drift_boost_times one more (Driving and
## Drift GDD section 7: 3 entries, brief: 3 tiers). Mirrored as KartDataCheck.DRIFT_TIER_COUNT. A format number, not tuning.
const DRIFT_TIER_COUNT: int = 3
## Exactly this many start boost entries: index 0 is "no boost", then levels 1, 2, 3 (Driving and Drift GDD
## 3.2 and 3.1.9). Mirrored as KartDataCheck.START_BOOST_COUNT. A format number, not tuning.
const START_BOOST_COUNT: int = 4
## Largest wall incidence angle in degrees (Kart Physics GDD 4.4: 0 parallel, 90 head-on). Pure geometry,
## not tuning; the native WALL_ANGLE_MAX_DEG is the same number.
const WALL_ANGLE_MAX_DEG: float = 90.0
## Every scalar float @export, in pack_native() key order (the packed schema, ADR-0007 section 2).
## tests/unit/data/vehicle_pack_native_test.gd pins this list to the script's float properties, so a
## new float field cannot be forgotten.
const NATIVE_FLOAT_KEYS: Array[String] = [
	"max_speed", "accel", "brake", "reverse_max", "coast_drag",
	"reverse_accel_frac", "overspeed_decel", "turn_rate", "full_steer_speed", "high_speed_steer_damp",
	"grip", "drift_grip", "drift_min_speed", "drift_start_steer", "drift_end_speed_frac",
	"drift_yaw_base", "drift_yaw_range", "drift_charge_steer_bonus", "boost_speed_mult", "boost_accel_mult",
	"start_countdown_time", "start_perfect_window", "start_good_window", "start_ok_window", "start_stall_time",
	"start_message_time", "spin_time", "spin_drag", "radius", "bump_knockback",
	"bump_half_length", "bump_radius", "bump_push_mult", "bump_speed_loss", "bump_full_impact_speed",
	"bump_restitution", "bump_knock_decay", "bump_knock_max", "bump_cooldown", "wall_hit_cooldown",
	"wall_friction_drag", "wall_scrape_min_angle", "wall_scrape_max_angle", "wall_scrape_friction_mult", "wall_impact_threshold_angle",
	"wall_impact_min_angle", "wall_impact_max_angle", "wall_impact_max_speed_loss", "wall_impact_slide_time", "wall_slide_grip",
	"wall_turnback_min_rate", "wall_turnback_max_rate", "hit_immunity_time", "ride_spring", "ride_damping",
	"ride_max_target_speed", "ride_max_gap", "slope_gravity", "bank_grip_gain", "air_gravity",
	"air_takeoff_gap", "air_yaw_accel", "air_yaw_max", "trick_window", "trick_boost_time",
	"trick_min_airtime", "bump_max_height_diff", "probe_lift", "ride_snap_margin", "sweep_center_height",
	"up_smoothing", "air_up_smoothing", "hop_speed"
]


## Plain data for the native core (ADR-0007 section 2): a flat Dictionary with fixed keys, in this
## order: schema_version, every key of NATIVE_FLOAT_KEYS (float), drift_tier_times,
## drift_boost_times, start_boost_times (PackedFloat32Array), hit_slowdown_profiles (a flat
## PackedFloat32Array of HIT_PROFILE_STRIDE floats per profile) and ground_probe_points
## (PackedVector3Array). Display name, ids, look and visual stats are not packed. The native side
## (KartDataCheck.validate_vehicle) checks every key and type. Adding a float @export means adding
## it to NATIVE_FLOAT_KEYS, to the native field list (native/src/kart/vehicle_params.h) and to the tests.
## [codeblock]
## var problem: String = KartDataCheck.validate_vehicle(stats.pack_native())
## [/codeblock]
func pack_native() -> Dictionary:
	var packed: Dictionary = {"schema_version": NATIVE_SCHEMA_VERSION}
	for key: String in NATIVE_FLOAT_KEYS:
		packed[key] = float(get(key))
	packed["drift_tier_times"] = drift_tier_times
	packed["drift_boost_times"] = drift_boost_times
	packed["start_boost_times"] = start_boost_times
	var rows: PackedFloat32Array = PackedFloat32Array()
	for profile: HitSlowdownProfile in hit_slowdown_profiles:
		if profile == null:
			# A null profile must not crash the packing: NaN makes the native finite check name the key.
			for _i in HIT_PROFILE_STRIDE:
				rows.append(NAN)
			continue
		rows.append(profile.duration)
		rows.append(profile.min_speed_frac)
		rows.append(profile.decel_frac)
	packed["hit_slowdown_profiles"] = rows
	packed["ground_probe_points"] = ground_probe_points
	return packed


## The load check (Driving and Drift AC-23, Kart Physics GDD section 7): "" when the data is usable,
## otherwise the first problem. The native KartDataCheck.validate_vehicle(pack_native()) applies the
## same rules (a test feeds both the same cases):
## - every float is finite;
## - drift_tier_times has at least one entry, the first is > 0, and each entry is after the one before;
## - drift_boost_times has exactly one more entry than drift_tier_times (index 0 is "no tier");
## - drift_tier_times has exactly DRIFT_TIER_COUNT entries (checked after the line above, so a wrong-length
##   boost list is named first);
## - drift_boost_times[0] is exactly 0.0, every entry is >= 0 and the list is non-decreasing (Driving and Drift E-23);
## - drift_yaw_range < drift_yaw_base, so every drift turns into its locked direction (Driving and Drift E-4, story 016);
## - radius, sweep_center_height, up_smoothing, air_up_smoothing and ride_max_gap are > 0; probe_lift and
##   ride_snap_margin are >= 0; ride_max_gap < air_takeoff_gap (Kart Physics GDD section 7; the pairing rule
##   wall_skin < radius is in KartDataLoader.pair_problem);
## - the wall angles keep the Kart Physics GDD section 7 order: 0 < wall_impact_max_angle <= 90,
##   wall_impact_min_angle < wall_impact_max_angle, and 0 <= wall_scrape_min_angle <=
##   wall_impact_threshold_angle < wall_scrape_max_angle <= 90 (WALL_ANGLE_MAX_DEG);
## - start_boost_times has exactly START_BOOST_COUNT finite entries (index 0 is "no boost");
## - ground_probe_points has MIN_PROBE_POINTS to MAX_PROBE_POINTS finite points;
## - hit_slowdown_profiles has exactly HIT_PROFILE_COUNT entries, none null, every value finite, duration >= 0,
##   min_speed_frac in [0, 1] and decel_frac >= 0 (Driving and Drift GDD section 7).
func layout_error() -> String:
	for key: String in NATIVE_FLOAT_KEYS:
		if not is_finite(float(get(key))):
			return "%s is not finite" % key
	if drift_tier_times.is_empty():
		return "drift_tier_times is empty (at least one tier)"
	for i in drift_tier_times.size():
		if not is_finite(drift_tier_times[i]):
			return "drift_tier_times[%d] is not finite" % i
	if not (drift_tier_times[0] > 0.0):
		return "drift_tier_times[0] is %s (tier times are > 0)" % drift_tier_times[0]
	for i in range(1, drift_tier_times.size()):
		if not (drift_tier_times[i] > drift_tier_times[i - 1]):
			return "drift_tier_times[%d] is %s, not after [%d] %s (tier times ascend)" % [i, drift_tier_times[i], i - 1, drift_tier_times[i - 1]]
	if drift_boost_times.size() != drift_tier_times.size() + 1:
		return "drift_boost_times has %d entries, expected %d (tiers + 1)" % [drift_boost_times.size(), drift_tier_times.size() + 1]
	for i in drift_boost_times.size():
		if not is_finite(drift_boost_times[i]):
			return "drift_boost_times[%d] is not finite" % i
	if drift_tier_times.size() != DRIFT_TIER_COUNT:
		return "drift_tier_times has %d entries, expected %d (3 tiers)" % [drift_tier_times.size(), DRIFT_TIER_COUNT]
	if drift_boost_times[0] != 0.0:
		return "drift_boost_times[0] is %s (index 0 is no tier and pays 0.0)" % drift_boost_times[0]
	for i in range(1, drift_boost_times.size()):
		if drift_boost_times[i] < 0.0:
			return "drift_boost_times[%d] is %s (>= 0)" % [i, drift_boost_times[i]]
		if drift_boost_times[i] < drift_boost_times[i - 1]:
			return "drift_boost_times[%d] is %s, below [%d] %s (non-decreasing)" % [i, drift_boost_times[i], i - 1, drift_boost_times[i - 1]]
	if not (drift_yaw_range < drift_yaw_base):
		return "drift_yaw_range is %s, not below drift_yaw_base %s (a drift must turn into its direction)" % [drift_yaw_range, drift_yaw_base]
	if not (radius > 0.0):
		return "radius is %s (> 0)" % radius
	if not (sweep_center_height > 0.0):
		return "sweep_center_height is %s (> 0)" % sweep_center_height
	if not (probe_lift >= 0.0):
		return "probe_lift is %s (>= 0)" % probe_lift
	if not (ride_snap_margin >= 0.0):
		return "ride_snap_margin is %s (>= 0)" % ride_snap_margin
	if not (up_smoothing > 0.0):
		return "up_smoothing is %s (> 0)" % up_smoothing
	if not (air_up_smoothing > 0.0):
		return "air_up_smoothing is %s (> 0)" % air_up_smoothing
	if not (ride_max_gap > 0.0):
		return "ride_max_gap is %s (> 0)" % ride_max_gap
	if not (ride_max_gap < air_takeoff_gap):
		return "ride_max_gap is %s, not below air_takeoff_gap %s" % [ride_max_gap, air_takeoff_gap]
	var wall_angles: String = _wall_angle_error()
	if not wall_angles.is_empty():
		return wall_angles
	if start_boost_times.size() != START_BOOST_COUNT:
		return "start_boost_times has %d entries, expected %d (no boost, then levels 1 to 3)" % [start_boost_times.size(), START_BOOST_COUNT]
	for i in start_boost_times.size():
		if not is_finite(start_boost_times[i]):
			return "start_boost_times[%d] is not finite" % i
	if ground_probe_points.size() < MIN_PROBE_POINTS or ground_probe_points.size() > MAX_PROBE_POINTS:
		return "ground_probe_points has %d points, expected %d to %d" % [ground_probe_points.size(), MIN_PROBE_POINTS, MAX_PROBE_POINTS]
	for i in ground_probe_points.size():
		if not ground_probe_points[i].is_finite():
			return "ground_probe_points[%d] is not finite" % i
	if hit_slowdown_profiles.size() != HIT_PROFILE_COUNT:
		return "hit_slowdown_profiles has %d profiles, expected %d (light, medium, heavy)" % [hit_slowdown_profiles.size(), HIT_PROFILE_COUNT]
	for i in hit_slowdown_profiles.size():
		var profile: HitSlowdownProfile = hit_slowdown_profiles[i]
		if profile == null:
			return "hit_slowdown_profiles[%d] is null" % i
		if not (is_finite(profile.duration) and is_finite(profile.min_speed_frac) and is_finite(profile.decel_frac)):
			return "hit_slowdown_profiles[%d] has a value that is not finite" % i
		if profile.duration < 0.0:
			return "hit_slowdown_profiles[%d].duration is %s (>= 0)" % [i, profile.duration]
		if profile.min_speed_frac < 0.0 or profile.min_speed_frac > 1.0:
			return "hit_slowdown_profiles[%d].min_speed_frac is %s (in [0, 1])" % [i, profile.min_speed_frac]
		if profile.decel_frac < 0.0:
			return "hit_slowdown_profiles[%d].decel_frac is %s (>= 0)" % [i, profile.decel_frac]
	return ""


## The wall angle part of layout_error() (Kart Physics GDD section 7; core-rebuild story 014 revision, owner
## 2026-12-03): "" or the first problem. The impact ramp divides by wall_impact_max_angle - wall_impact_min_angle, the
## turnback ratio by wall_impact_max_angle and the scrape fade by wall_scrape_max_angle - wall_impact_threshold_angle.
func _wall_angle_error() -> String:
	if not (wall_impact_max_angle > 0.0):
		return "wall_impact_max_angle is %s (> 0: the turnback ratio divides by it)" % wall_impact_max_angle
	if not (wall_impact_min_angle < wall_impact_max_angle):
		return "wall_impact_min_angle is %s, not below wall_impact_max_angle %s" % [wall_impact_min_angle, wall_impact_max_angle]
	if not (wall_impact_max_angle <= WALL_ANGLE_MAX_DEG):
		return "wall_impact_max_angle is %s (<= %s)" % [wall_impact_max_angle, WALL_ANGLE_MAX_DEG]
	if not (wall_scrape_min_angle >= 0.0):
		return "wall_scrape_min_angle is %s (>= 0)" % wall_scrape_min_angle
	if not (wall_scrape_min_angle <= wall_impact_threshold_angle):
		return "wall_scrape_min_angle is %s, above wall_impact_threshold_angle %s" % [wall_scrape_min_angle, wall_impact_threshold_angle]
	if not (wall_scrape_max_angle > wall_impact_threshold_angle):
		return "wall_scrape_max_angle is %s, not above wall_impact_threshold_angle %s" % [wall_scrape_max_angle, wall_impact_threshold_angle]
	if not (wall_scrape_max_angle <= WALL_ANGLE_MAX_DEG):
		return "wall_scrape_max_angle is %s (<= %s)" % [wall_scrape_max_angle, WALL_ANGLE_MAX_DEG]
	return ""
