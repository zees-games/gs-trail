class_name GSTrailEmitter
extends Node3D

## Follows a node and keeps a ribbon of where it has been. Place it anywhere; the target comes from a GSNodeRef.

const CHANNEL := "trail"
## The node to follow, resolved against this emitter. Default: the parent.
@export var target: GSNodeRef
## Height above the node's origin (the feet) the ribbon is drawn at.
@export var lift := 0.9
var config: GSTrailConfig = GSTrailConfig.new()
var def: GSTrailDef
var registry: GSTrailRegistry

## The Rust ribbon, which keeps the points and draws them; null without GameSpice Sim.
var _native: RefCounted
var _target: Node3D
var _mesh_node: MeshInstance3D
var _mesh: ImmediateMesh


func _init() -> void:
	_native = GSTrailNative.ribbon()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	if target == null:
		target = GSNodeRef.new()
		target.mode = GSNodeRef.Mode.PARENT
	var res := target.resolve(self)
	if res.ok and res.value is Node3D:
		_target = res.value
	else:
		GSLog.warn(CHANNEL, "emitter has no 3D target", {"path": str(get_path())})
	if DisplayServer.get_name() != "headless":
		_mesh = ImmediateMesh.new()
		_mesh_node = MeshInstance3D.new()
		_mesh_node.mesh = _mesh
		_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh_node)
		if _native != null:
			_native.attach(_mesh)  # perf-lint: allow dynamic_call (gs-sim is asked by name)


## Chooses what is drawn. A null def clears the ribbon.
func set_trail(p_def: GSTrailDef) -> void:
	def = p_def
	if def == null:
		clear()
	if _mesh_node != null:
		_mesh_node.material_override = null if def == null else _material()


func clear() -> void:
	if _native != null:
		_native.clear()  # perf-lint: allow dynamic_call (gs-sim is asked by name)


func point_count() -> int:
	return 0 if _native == null else int(_native.count())  # perf-lint: allow dynamic_call (gs-sim is asked by name)


func _physics_process(delta: float) -> void:
	if _target != null and is_instance_valid(_target):
		sample(_target.global_position, delta)
	else:
		sample(Vector3.INF, delta)


## Advances time by [param delta] and records [param pos] when it moved far enough. INF only ages the ribbon. Public so a test or a server without physics can drive it.
func sample(pos: Vector3, delta: float) -> void:
	if _native == null:
		return
	var recording := GSTrailNative.set_rules(_native, def, config, 1.0)
	var eye := Vector3.INF
	var into := Transform3D.IDENTITY
	if recording and _mesh != null:
		_native.set_look(GSTrailNative.width_of(def, config), def.lifetime, lift, def.color, config.cull_distance)  # perf-lint: allow dynamic_call (gs-sim is asked by name)
		if is_inside_tree():
			var cam := get_viewport().get_camera_3d()
			if cam != null:
				eye = cam.global_position
			into = global_transform.affine_inverse()
	_native.step(delta, pos, recording, eye, into)  # perf-lint: allow dynamic_call (gs-sim is asked by name)


func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_repeat = false
	m.blend_mode = {"add": BaseMaterial3D.BLEND_MODE_ADD, "mul": BaseMaterial3D.BLEND_MODE_MUL}.get(def.blend, BaseMaterial3D.BLEND_MODE_MIX)
	if registry != null:
		m.albedo_texture = registry.texture_for(def.id)
	return m


func describe() -> String:
	return "GSTrailEmitter: %s, %d points, target %s" % [def.id if def != null else "none", point_count(), str(_target.get_path()) if _target != null and _target.is_inside_tree() else "none"]
