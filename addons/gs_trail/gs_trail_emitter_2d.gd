class_name GSTrailEmitter2D
extends GSSimTrail2DNode

## The ribbon of a 2D game: follows its parent and draws where it has been, under it. Trails are measured in metres and a 2D world is not, so the figure says how many of its units make one: `trail_units() -> float` on the figure, else [member units].

const CHANNEL := "trail"
## Method a figure may have: world units per metre right now (a figure that grows makes its ribbon grow too).
const UNITS_METHOD := &"trail_units"

## World units per metre when the figure has no [constant UNITS_METHOD].
@export var units := 40.0
var config: GSTrailConfig = GSTrailConfig.new()
var def: GSTrailDef
var registry: GSTrailRegistry

## The Rust ribbon, or null without GameSpice Sim: it keeps the points and draws them.
var _native: RefCounted
var _image: Texture2D = null


func _init() -> void:
	_native = GSTrailNative.ribbon()


func _ready() -> void:
	top_level = true
	show_behind_parent = true
	global_transform = Transform2D.IDENTITY


func clear() -> void:
	if _native != null:
		_native.clear()  # perf-lint: allow dynamic_call (gs-sim is asked by name)
	queue_redraw()


func point_count() -> int:
	return 0 if _native == null else int(_native.count())  # perf-lint: allow dynamic_call (gs-sim is asked by name)


## World units per metre for the figure this follows.
func units_now() -> float:
	var figure := get_parent()
	if figure != null and figure.has_method(UNITS_METHOD):
		return maxf(float(figure.call(UNITS_METHOD)), 0.001)
	return maxf(units, 0.001)


## Advances time by [param delta] and records [param pos] when it moved far enough. INF only ages the ribbon.
func sample(pos: Vector2, delta: float) -> void:
	if _native != null:
		_native.sample_flat(self, pos, delta)  # perf-lint: allow dynamic_call (gs-sim is asked by name)


func _lifetime() -> float:
	if def == null:
		return 0.0
	return GSTrailNative.lifetime_of(def, config)


## For tests and tools, never per frame: the ribbon as screen quads: {vertices: PackedVector2Array, uvs, alphas}; pure enough for a test.
func geometry() -> Dictionary:
	var flat := PackedVector2Array()
	if _native == null or def == null or point_count() < 2:
		return {"vertices": flat, "uvs": PackedVector2Array(), "alphas": PackedFloat32Array()}
	var points: PackedVector3Array = _native.points()  # perf-lint: allow dynamic_call (gs-sim is asked by name)
	var times: PackedFloat64Array = _native.times()  # perf-lint: allow dynamic_call (gs-sim is asked by name)
	var clock: float = _native.clock()  # perf-lint: allow dynamic_call (gs-sim is asked by name)
	var ages := PackedFloat32Array()
	for t in times:
		ages.append(clock - t)
	var width := GSTrailNative.width_of(def, config) * units_now()
	var last := points[points.size() - 1]
	var s: Dictionary = GSTrailRibbon.strip(points, ages, width, _lifetime(), Vector3(last.x, last.y, 1000000.0))
	for v: Vector3 in s["vertices"]:
		flat.append(Vector2(v.x, v.y))
	return {"vertices": flat, "uvs": s["uvs"], "alphas": s["alphas"]}


func describe() -> String:
	return "GSTrailEmitter2D: %s, %d points" % [def.id if def != null else "none", point_count()]
