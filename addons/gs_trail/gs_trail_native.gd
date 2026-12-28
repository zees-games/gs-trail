class_name GSTrailNative
extends RefCounted

## The ribbon of an emitter is GameSpice Sim's GSSimWornTrail: it owns the points and draws them. There is no script
## twin; without the library one error says so and nothing is drawn.

const CLASS := &"GSSimWornTrail"

static var _told := false


## A new ribbon, or null (told once) when GameSpice Sim is not there.
static func ribbon() -> RefCounted:
	if ClassDB.class_exists(CLASS):
		return ClassDB.instantiate(CLASS)
	if not _told:
		_told = true
		push_error("gs-trail needs GameSpice Sim (GSSimWornTrail); trails are not drawn")
	return null


## Passes [param def] and [param config] on; both may change at any time, so an emitter does this each step. Returns
## whether a point may be recorded.
static func set_rules(ribbon: RefCounted, def: GSTrailDef, config: GSTrailConfig, per_metre: float) -> bool:
	if def == null:
		ribbon.set_rules(0.0, 0.0, 0.0, 0)  # perf-lint: allow dynamic_call (gs-sim is asked by name)
		return false
	ribbon.set_rules(lifetime_of(def, config), config.min_step * per_metre, config.teleport_distance * per_metre, config.max_points)  # perf-lint: allow dynamic_call (gs-sim is asked by name)
	return config.enabled


## Seconds a point of [param def] lives under [param config].
static func lifetime_of(def: GSTrailDef, config: GSTrailConfig) -> float:
	return def.lifetime if config.max_lifetime <= 0.0 else minf(def.lifetime, config.max_lifetime)


## Metres wide [param def] is drawn under [param config].
static func width_of(def: GSTrailDef, config: GSTrailConfig) -> float:
	return def.width if config.max_width <= 0.0 else minf(def.width, config.max_width)
