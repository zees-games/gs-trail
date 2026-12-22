class_name GSTrailNative
extends RefCounted

## The Rust half of an emitter: GameSpice Sim's GSSimWornTrail, which owns the points and draws the ribbon. Without the
## library, with [member enabled] off, or for a subclass that overrides what it replaces, the emitter runs its script.

const CLASS := &"GSSimWornTrail"

## Off keeps emitters made from now on in GDScript.
static var enabled := true


## A new ribbon for [param emitter], or null for the script path. [param hooks] are the methods of [param base] a
## subclass may override that the Rust half would not call.
static func ribbon_for(emitter: Node, base: Script, hooks: PackedStringArray) -> RefCounted:
	if not enabled or not ClassDB.class_exists(CLASS) or GSNativeHooks.overridden(emitter, base, hooks, "worn trail"):
		return null
	return ClassDB.instantiate(CLASS)


## Passes [param def] and [param config] on; both may change at any time, so an emitter does this each step. Returns
## whether a point may be recorded.
static func set_rules(ribbon: RefCounted, def: GSTrailDef, config: GSTrailConfig, per_metre: float) -> bool:
	if def == null:
		ribbon.set_rules(0.0, 0.0, 0.0, 0)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		return false
	ribbon.set_rules(lifetime_of(def, config), config.min_step * per_metre, config.teleport_distance * per_metre, config.max_points)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	return config.enabled


## Seconds a point of [param def] lives under [param config].
static func lifetime_of(def: GSTrailDef, config: GSTrailConfig) -> float:
	return def.lifetime if config.max_lifetime <= 0.0 else minf(def.lifetime, config.max_lifetime)


## Metres wide [param def] is drawn under [param config].
static func width_of(def: GSTrailDef, config: GSTrailConfig) -> float:
	return def.width if config.max_width <= 0.0 else minf(def.width, config.max_width)
