class_name GSTrailEmitter2D
extends Node2D

## The ribbon of a 2D game: follows its parent and draws where it has been, under it. Trails are measured in metres and a 2D world is not, so the figure says how many of its units make one: `trail_units() -> float` on the figure, else [member units].

const CHANNEL := "trail"
## Method a figure may have: world units per metre right now (a figure that grows makes its ribbon grow too).
const UNITS_METHOD := &"trail_units"

## Overriding one of these keeps a subclass on the script path (see [GSTrailNative]).
const HOOKS: PackedStringArray = ["sample", "clear", "geometry", "_draw"]

## World units per metre when the figure has no [constant UNITS_METHOD].
@export var units := 40.0
var config: GSTrailConfig = GSTrailConfig.new()
var def: GSTrailDef
var registry: GSTrailRegistry

## The Rust ribbon, or null. With one, the points live there and the script members below stay empty.
var _native: RefCounted
var _points := PackedVector3Array()
var _times := PackedFloat64Array()
var _clock := 0.0


func _init() -> void:
	_native = GSTrailNative.ribbon_for(self, GSTrailEmitter2D, HOOKS)


func _ready() -> void:
	top_level = true
	show_behind_parent = true
	global_transform = Transform2D.IDENTITY


## Chooses what is drawn. A null def clears the ribbon.
func set_trail(p_def: GSTrailDef) -> void:
	def = p_def
	if def == null:
		clear()
	var mat := CanvasItemMaterial.new()
	var blend := def.blend if def != null else "mix"
	mat.blend_mode = {"add": CanvasItemMaterial.BLEND_MODE_ADD, "mul": CanvasItemMaterial.BLEND_MODE_MUL}.get(blend, CanvasItemMaterial.BLEND_MODE_MIX)
	material = mat
	queue_redraw()


func clear() -> void:
	_points.clear()
	_times.clear()
	if _native != null:
		_native.clear()  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	queue_redraw()


func point_count() -> int:
	return _points.size() if _native == null else int(_native.count())  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed


## World units per metre for the figure this follows.
func units_now() -> float:
	var figure := get_parent()
	if figure != null and figure.has_method(UNITS_METHOD):
		return maxf(float(figure.call(UNITS_METHOD)), 0.001)
	return maxf(units, 0.001)


func _process(delta: float) -> void:
	var figure := get_parent() as Node2D
	sample(figure.global_position if figure != null and figure.is_visible_in_tree() else Vector2.INF, delta)


## Advances time by [param delta] and records [param pos] when it moved far enough. INF only ages the ribbon.
func sample(pos: Vector2, delta: float) -> void:
	if _native != null:
		var recording := GSTrailNative.set_rules(_native, def, config, units_now())
		_native.step_flat(delta, pos, recording)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		queue_redraw()
		return
	_clock += delta
	var lifetime := _lifetime()
	while not _times.is_empty() and _clock - _times[0] > lifetime:
		_points.remove_at(0)
		_times.remove_at(0)
	if def != null and config.enabled and pos != Vector2.INF:
		var at := Vector3(pos.x, pos.y, 0.0)
		var per_metre := units_now()
		var moved := INF if _points.is_empty() else _points[_points.size() - 1].distance_to(at)
		if config.teleport_distance > 0.0 and not _points.is_empty() and moved > config.teleport_distance * per_metre:
			clear()
		if moved >= config.min_step * per_metre:
			_points.append(at)
			_times.append(_clock)
			if config.max_points > 0 and _points.size() > config.max_points:
				_points.remove_at(0)
				_times.remove_at(0)
	queue_redraw()


func _lifetime() -> float:
	if def == null:
		return 0.0
	return GSTrailNative.lifetime_of(def, config)


## The ribbon as screen quads: {vertices: PackedVector2Array, uvs, alphas}; pure enough for a test.
func geometry() -> Dictionary:
	if _native != null:
		_points = _native.points()  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		_times = _native.times()  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		_clock = _native.clock()  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	var flat := PackedVector2Array()
	if def == null or _points.size() < 2:
		return {"vertices": flat, "uvs": PackedVector2Array(), "alphas": PackedFloat32Array()}
	var ages := PackedFloat32Array()
	for t in _times:
		ages.append(_clock - t)
	var width := GSTrailNative.width_of(def, config) * units_now()
	var last := _points[_points.size() - 1]
	var s: Dictionary = GSTrailRibbon.strip(_points, ages, width, _lifetime(), Vector3(last.x, last.y, 1000000.0))
	for v: Vector3 in s["vertices"]:
		flat.append(Vector2(v.x, v.y))
	return {"vertices": flat, "uvs": s["uvs"], "alphas": s["alphas"]}


func _draw() -> void:
	var texture := registry.texture_for(def.id) if registry != null and def != null else null
	var image := texture.get_rid() if texture != null else RID()
	if _native != null:
		if def != null:
			_native.set_look(GSTrailNative.width_of(def, config) * units_now(), _lifetime(), 0.0, def.color, 0.0)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
			_native.draw_flat(get_canvas_item(), image)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
		return
	var g := geometry()
	var v: PackedVector2Array = g["vertices"]
	if v.size() < 4:
		return
	var alphas: PackedFloat32Array = g["alphas"]
	var cols := PackedColorArray()
	for a in alphas:
		cols.append(Color(def.color, def.color.a * a))
	# Indexed triangles: a quad folded by a sharp turn makes draw_polygon's triangulation fail.
	var idx := PackedInt32Array()
	for i in range(0, v.size() - 2, 2):
		idx.append_array([i, i + 1, i + 3, i, i + 3, i + 2])
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, v, cols, g["uvs"], PackedInt32Array(), PackedFloat32Array(), image)


func describe() -> String:
	return "GSTrailEmitter2D: %s, %d points" % [def.id if def != null else "none", point_count()]
