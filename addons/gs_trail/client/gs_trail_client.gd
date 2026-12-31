class_name GSTrailClient
extends GSSimTrailClient

## The client half of player trails: asks the server to equip, and draws a ribbon behind every player the server says wears one. An id is drawn from the loaded pack, or from the def the server sent with it, whose image is downloaded once through [member image_fn]; an id with neither draws nothing.

const CHANNEL := "trail"
## The server rule advertising its trail pack as "<content id>@<version>".
const PACK_CVAR := "sv_trail_pack"
## gs-server's GSConVar.FLAG_NOTIFY (notify cvars are the query rules), copied so this file parses without gs-server; net_selftest checks the two agree.
const NOTIFY_FLAG := 1 << 3
const EMITTER_SCRIPT := "res://addons/gs_trail/gs_trail_emitter.gd"
const EMITTER_2D_SCRIPT := "res://addons/gs_trail/gs_trail_emitter_2d.gd"
const EMITTER_META := &"gs_trail_emitter"
## Milliseconds before an image that failed to download is asked for again.
const IMAGE_RETRY_MS := 60000

signal changed(actor: int, id: String)

## A gs-trail GSTrailRegistry, filled by the pack (see [method fetch_pack]).
var registry: Object
## func(actor: int) -> Node: the figure to follow (Node3D, or Node2D in a 2D game), or null when it is not in the scene yet.
var node_for: Callable = Callable()
## actor peer id -> trail id.
var worn: Dictionary = {}

## func(id: String) -> bool: replaces the net for [method request] (see GSTrailEnvelope).
var send_fn: Callable = Callable()
## func(url: String, max_bytes: int) -> GSResult of PackedByteArray (may await): downloads a catalog trail's image. Unset, such a trail is drawn in its plain colour.
var image_fn: Callable = Callable()
var _net: GSNetManager = null
## image url -> true while its download runs.
var _fetching: Dictionary[String, bool] = {}
## image url -> msec of the last failed download.
var _failed_at: Dictionary[String, int] = {}


## Registers the type and listens. Call before the schema is sealed.
func attach(net: GSNetManager, p_registry: Object) -> GSResult:
	var made := GSTrailMessage.register(net)
	if not made.ok:
		return made
	_net = net
	registry = p_registry
	return net.messages.on(GSTrailMessage.NAME, _on_message)


## Asks the server to wear [param id] ("" takes it off). The server decides; the answer arrives as [signal changed].
func request(id: String) -> GSResult:
	if send_fn.is_valid():
		var sent: bool = send_fn.call(id)
		return GSResult.success(id) if sent else GSResult.fail(GSError.CODE_STATE, "trail request not sent")
	if _net == null:
		return GSResult.fail(GSError.CODE_STATE, "trail client is not attached")
	var m := GSTrailMessage.new()
	m.id = id
	return _net.send(m)


## Draws again: after the pack arrived late, or a figure spawned.
func refresh() -> void:
	for actor: int in worn:
		_apply(actor)


## The ribbon on [param figure], or null; a freed one does not count.
static func emitter_of(figure: Node) -> Node:
	var at: Variant = figure.get_meta(EMITTER_META) if figure.has_meta(EMITTER_META) else null
	return at as Node if is_instance_valid(at) and not (at as Node).is_queued_for_deletion() else null


## "<id>@<version>" from the server's rules, or an empty array.
static func pack_from_rules(rules: Dictionary) -> PackedStringArray:
	return GSTrailConfig.parse_pack(String(rules.get(PACK_CVAR, "")))


## The rule value for a published pack: what [method advertise] puts in [constant PACK_CVAR].
static func pack_rule(content_id: String, version: String) -> String:
	return "%s@%s" % [content_id, version]


## The server half: registers [constant PACK_CVAR] on a gs-server console registry (duck-typed, `cvar(name, value, description, flags)`) as a notify cvar, so the query rules carry it to a joining client. Success holds the GSConVar; set its value again after publishing a new pack version. An empty [member GSTrailConfig.pack] registers nothing and succeeds with null.
static func advertise(console: Object, config: GSTrailConfig) -> GSResult:
	if config == null:
		return GSResult.fail(GSError.CODE_INVALID, "trail advertise: no config")
	var valid := config.validate()
	if not valid.ok:
		return valid
	var value := config.pack.strip_edges()
	if value.is_empty():
		return GSResult.success(null)
	if console == null or not console.has_method(&"cvar"):
		return GSResult.fail(GSError.CODE_UNSUPPORTED, "trail advertise: no console to register %s on" % PACK_CVAR)
	var cv: Object = console.call(&"cvar", PACK_CVAR, value, "The trail pack a client downloads before it joins, <content id>@<version>.", NOTIFY_FLAG)
	if cv == null:
		return GSResult.fail(GSError.CODE_STATE, "trail advertise: %s was not registered" % PACK_CVAR)
	return GSResult.success(cv)


## The pre-join step: ensures the server's one trail pack through a GSCloudClient (duck-typed) and loads it into [member registry]. Success holds the trail count; a failure means join without trails.
func fetch_pack(cloud: Object, rules: Dictionary) -> GSResult:
	var pack := pack_from_rules(rules)
	if pack.is_empty():
		return GSResult.success(0)
	var pack_script := load("res://addons/gs_trail/gs_trail_pack.gd") as GDScript
	if pack_script == null or registry == null:
		return GSResult.fail(GSError.CODE_UNSUPPORTED, "gs-trail is not linked")
	var res: GSResult = await pack_script.call(&"fetch", cloud, pack[0], pack[1], registry)
	if res.ok:
		refresh()
	else:
		GSLog.warn(CHANNEL, "trail pack fetch failed, joining without trails", {"code": res.code()})
	return res


## The server says [param actor] now wears [param id] ("" none). [param def] is what it sent to draw a catalog trail by.
func receive(actor: int, id: String, def: Dictionary = {}) -> void:  # perf-lint: allow untyped_array one message per equip
	if actor <= 0 or not GSTrailMessage.valid_wire_id(id):
		return
	if not def.is_empty() and registry is GSTrailRegistry and def.get("id") == id:
		var reg := registry as GSTrailRegistry
		var made := GSTrailDef.from_dict(def, reg.config.limits())
		if made.ok:
			var _taken := reg.add_remote(made.value)
		else:
			GSLog.debug(CHANNEL, "trail def refused", {"id": id, "why": made.error.message})  # perf-lint: allow alloc a refused def only
	if id.is_empty():
		worn.erase(actor)
	else:
		worn[actor] = id
	_apply(actor)
	changed.emit(actor, id)


func _on_message(message: GSNetMessage) -> void:
	var m := message as GSTrailMessage
	if m != null:
		receive(m.actor, m.id)


func _fetch_image(def: GSTrailDef) -> void:
	var reg := registry as GSTrailRegistry
	var res: GSResult = await image_fn.call(def.image_url, reg.config.max_upload_bytes)  # perf-lint: allow dynamic_call once per image
	if res != null and res.ok and res.value is PackedByteArray:
		res = reg.set_image(def.id, res.value)
	_fetching.erase(def.image_url)
	if res == null or not res.ok:
		_failed_at[def.image_url] = Time.get_ticks_msec()
		GSLog.warn(CHANNEL, "trail image not downloaded, drawn in its plain colour", {"id": def.id, "why": res.error.message if res != null else "no answer"})  # perf-lint: allow alloc a failed download only
	else:
		_failed_at.erase(def.image_url)
	for actor: int in worn.keys():
		if worn[actor] == def.id:
			_apply(actor)
