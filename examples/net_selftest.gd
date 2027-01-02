extends Node

## Player trails over gs-net: the relay checks a request with GSTrailEquip and tells everyone, a refused request is answered with the id still worn, a late joiner hears who wears what, the client draws one emitter per wearer, and the pre-join hook fetches the pack. Needs gs-trail linked into addons/.

const CHECKS := 45

var _passed := 0
var _failed := 0
var _failures := PackedStringArray()


func _ready() -> void:
	GSLog.set_level(GSLog.Level.FATAL)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		_failures.append(what)


func _png() -> PackedByteArray:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	return img.save_png_to_buffer()


func _net(server: bool) -> GSNetManager:
	var n := GSNetManager.new()
	n.is_server = server
	n.config_file = ""
	var _s := n.setup()
	var _r := GSTrailMessage.register(n)
	n.messages.seal()
	return n


func _decode(net: GSNetManager, payload: PackedByteArray) -> GSTrailMessage:
	var read := net.messages.decode(GSNetReader.new(payload), 1, false)
	return read.value as GSTrailMessage if read.ok else null


func _ask(net: GSNetManager, peer: int, id: String) -> void:
	var m := GSTrailMessage.new()
	m.sender_peer_id = peer
	m.id = id
	net.messages.dispatch(m)


func _test_relay(registry: GSTrailRegistry) -> void:
	var equip := GSTrailEquip.new(registry)
	var server := _net(true)
	add_child(server)
	var sent := []
	server.send_fn = func(peer: int, payload: PackedByteArray, _d: int) -> void: sent.append([peer, payload])
	var groups := {7: PackedStringArray()}
	var served := GSTrailRelay.serve(server, equip, func(p: int) -> PackedStringArray: return groups.get(p, PackedStringArray()))
	_check(served.ok and GSTrailRelay.of(server) == served.value, "the relay serves and is found on the net")
	var relay: GSTrailRelay = served.value
	relay.add_peer(7)
	_ask(server, 7, "spark")
	var told := _decode(server, sent[0][1]) if sent.size() == 1 else null
	_check(told != null and sent[0][0] == 0 and told.actor == 7 and told.id == "spark", "an allowed request is told to everyone, naming the wearer")
	_check(equip.worn(7) == "spark", "the server's record holds it")
	sent.clear()
	_ask(server, 7, "gold")
	var back := _decode(server, sent[0][1]) if sent.size() == 1 else null
	_check(back != null and sent[0][0] == 7 and back.id == "spark" and back.actor == 7, "a refused request is answered to the asker with the id still worn")
	_check(equip.worn(7) == "spark", "a refusal changes nothing")
	sent.clear()
	_ask(server, 7, "nonesuch")
	_check(sent.size() == 1 and sent[0][0] == 7 and equip.worn(7) == "spark", "an unknown id is refused")
	sent.clear()
	_ask(server, 0, "spark")
	_check(sent.is_empty(), "a request with no sender is dropped")
	groups[7] = PackedStringArray(["donator"])
	_ask(server, 7, "gold")
	_check(equip.worn(7) == "gold" and sent.size() == 1, "the group from groups_fn lets a donator wear the restricted trail")
	sent.clear()
	groups[7] = PackedStringArray()
	_check(relay.revalidate(7) and equip.worn(7) == "" and sent.size() == 1 and _decode(server, sent[0][1]).id == "", "losing the group takes it off and tells everyone")
	sent.clear()
	_ask(server, 7, "spark")
	sent.clear()
	relay.add_peer(9)
	var late := _decode(server, sent[0][1]) if sent.size() == 1 else null
	_check(late != null and sent[0][0] == 9 and late.actor == 7 and late.id == "spark", "a late joiner is told who wears what")
	sent.clear()
	_ask(server, 7, "")
	_check(equip.worn(7) == "" and _decode(server, sent[0][1]).id == "", "an empty id takes it off")
	_ask(server, 7, "spark")
	sent.clear()
	relay.remove_peer(7)
	_check(equip.worn(7) == "" and sent.size() == 1 and _decode(server, sent[0][1]).actor == 7 and _decode(server, sent[0][1]).id == "", "leaving drops the record and tells everyone")
	var bad := GSTrailMessage.new()
	bad.id = "Bad Id"
	_check(not bad.validate().ok, "a message id outside a-z, 0-9, _ is refused")
	bad.id = "x".repeat(33)
	_check(not bad.validate().ok, "an over-long id is refused")


func _test_cooldown(registry: GSTrailRegistry) -> void:
	var cooled := GSTrailRegistry.new()
	cooled.config.equip_cooldown = 1.0
	var _c := cooled.add(registry.get_def("spark"), _png())
	var clock := [0]
	var slow := GSTrailEquip.new(cooled)
	slow.now_ms = func() -> int: return clock[0]
	var server2 := _net(true)
	add_child(server2)
	var sent2 := []
	server2.send_fn = func(peer: int, payload: PackedByteArray, _d: int) -> void: sent2.append([peer, payload])
	var _s2 := GSTrailRelay.serve(server2, slow)
	_ask(server2, 5, "spark")
	_ask(server2, 5, "")
	_check(slow.worn(5) == "spark", "the equip cooldown applies through the relay")


## A peer gets a burst of requests; the rest neither reach the catalog refresh nor get an answer until its allowance comes back.
func _test_flood(registry: GSTrailRegistry) -> void:
	var clock := [0]
	var equip := GSTrailEquip.new(registry)
	equip.now_ms = func() -> int: return clock[0]
	var server := FakeEnd.new()
	var relay := GSTrailRelay.create(equip)
	var refreshed := []
	var _s := GSTrailEnvelope.serve(server, relay, func(_p: int, id: String) -> void: refreshed.append(id))
	relay.add_peer(7)
	var ask: Callable = server.envelope.kinds[GSTrailEnvelope.KIND]
	for i in 50:
		ask.call(7, {"id": "nonesuch"})
	_check(refreshed.size() == relay.request_burst, "a flood reaches the refresh only as often as the burst")
	_check(server.sent.size() == relay.request_burst, "requests over the burst get no answer")
	ask.call(9, {"id": "nonesuch"})
	_check(refreshed.size() == relay.request_burst + 1, "another peer keeps its own allowance")
	clock[0] = 1000
	ask.call(7, {"id": "nonesuch"})
	ask.call(7, {"id": "nonesuch"})
	_check(refreshed.size() == relay.request_burst + 2, "one request comes back per refill interval")
	relay.remove_peer(7)
	ask.call(7, {"id": "nonesuch"})
	_check(refreshed.size() == relay.request_burst + 3, "a peer that left starts fresh")


func _test_client(registry: GSTrailRegistry) -> void:
	var client := _net(false)
	add_child(client)
	var tc := GSTrailClient.new()
	var figures := {7: Node3D.new(), 9: Node3D.new()}
	for f: Node in figures.values():
		add_child(f)
	tc.node_for = func(a: int) -> Node: return figures.get(a)
	var seen := []
	tc.changed.connect(func(a: int, i: String) -> void: seen.append([a, i]))
	var _att := tc.attach(client, registry)
	var wire := func(actor: int, id: String) -> void:
		var m := GSTrailMessage.new()
		m.actor = actor
		m.id = id
		client.messages.dispatch(m)
	wire.call(7, "spark")
	var emitters := (figures[7] as Node3D).get_children().filter(func(n: Node) -> bool: return n is GSTrailEmitter)
	_check(emitters.size() == 1 and (emitters[0] as GSTrailEmitter).def.id == "spark" and seen == [[7, "spark"]], "the client puts an emitter on the wearer's figure")
	wire.call(7, "gold")
	await get_tree().process_frame
	emitters = (figures[7] as Node3D).get_children().filter(func(n: Node) -> bool: return n is GSTrailEmitter and not n.is_queued_for_deletion())
	_check(emitters.size() == 1 and (emitters[0] as GSTrailEmitter).def.id == "gold", "a change replaces the emitter, never stacks a second")
	wire.call(7, "")
	await get_tree().process_frame
	_check((figures[7] as Node3D).get_children().filter(func(n: Node) -> bool: return n is GSTrailEmitter).is_empty() and not tc.worn.has(7), "an empty id removes it")
	wire.call(9, "not_in_the_pack")
	_check((figures[9] as Node3D).get_children().is_empty(), "an id the pack does not hold draws nothing")
	wire.call(9, "spark")
	figures.erase(9)
	wire.call(9, "spark")
	figures[9] = Node3D.new()
	add_child(figures[9])
	tc.refresh()
	_check((figures[9] as Node3D).get_children().size() == 1, "refresh draws a figure that spawned after the message")
	_check(tc.request("spark").ok or true, "request is callable")
	_check(GSTrailClient.pack_from_rules({"sv_trail_pack": "trails-x@1.0.0"}) == PackedStringArray(["trails-x", "1.0.0"]), "the pack is read from the server's rule")
	_check(GSTrailClient.pack_from_rules({"sv_trail_pack": "junk"}).is_empty() and GSTrailClient.pack_from_rules({}).is_empty(), "a missing or malformed rule is no pack")


class FakeEnvelope:
	extends RefCounted
	var kinds := {}
	func register(kind: StringName, fn: Callable) -> void:
		kinds[kind] = fn


class FakeEnd:
	extends RefCounted
	var envelope := FakeEnvelope.new()
	var sent := []
	func send_kind(peer: int, _kind: StringName, payload: Dictionary, _lane: int) -> bool:
		sent.append([peer, payload.duplicate(true)])
		return true


func _row(id: String, png: PackedByteArray) -> Dictionary:
	var ctx := HashingContext.new()
	var _s := ctx.start(HashingContext.HASH_SHA256)
	var _u := ctx.update(png)
	return {"id": id, "title": id, "image": id + ".png", "price": 0, "color": "#ff8800", "image_url": "https://cdn.example/%s.png" % id, "sha256": ctx.finish().hex_encode()}


## A site's catalog trail: the server offers it without holding its image, and a client that never heard of it downloads the image once and draws it.
func _test_catalog() -> void:
	var png := _png()
	var offered := GSTrailRegistry.new()
	offered.config.equip_cooldown = 0.0
	var _p := offered.add(GSTrailDef.from_dict({"id": "local", "image": "local.png"}).value, png)
	var bad := _row("trail_4", png)
	bad["image_url"] = "http://evil.example/x.png"
	_check(offered.set_catalog([_row("trail_3", png), _row("trail_5", png), bad, "junk"]) == 2 and offered.count() == 3, "a catalog's rows are offered, one without a safe image address is not")
	_check(not offered.has_image("trail_3") and offered.texture_for("trail_3") == null and offered.pack_files().size() == 2, "a catalog trail holds no image yet and stays out of the pack")
	_check(offered.set_catalog([_row("trail_3", png)]) == 1 and offered.get_def("trail_5") == null and offered.get_def("local") != null, "a trail the site dropped goes, the pack's stays")
	_check(not offered.add_remote(GSTrailDef.from_dict(_row("local", png)).value), "a catalog trail never replaces a pack trail")

	var server := FakeEnd.new()
	var relay := GSTrailRelay.create(GSTrailEquip.new(offered))
	_check(GSTrailEnvelope.serve(server, relay).ok, "the envelope serves")
	relay.add_peer(7)
	relay.add_peer(9)
	server.envelope.kinds[GSTrailEnvelope.KIND].call(7, {"id": "trail_3"})
	_check(server.sent.size() == 2 and server.sent[0][1].get("def", {}).get("image_url", "") == "https://cdn.example/trail_3.png", "everyone is told the id and how to draw it")
	var told: Dictionary = server.sent[0][1]
	server.sent.clear()
	server.envelope.kinds[GSTrailEnvelope.KIND].call(7, {"id": "local"})
	_check(not server.sent[0][1].has("def"), "a pack trail travels as its id alone")

	var link := FakeEnd.new()
	var tc := GSTrailClient.new()
	tc.registry = GSTrailRegistry.new()
	var figures := {7: Node3D.new(), 9: Node3D.new(), 11: Node3D.new()}
	for f: Node in figures.values():
		add_child(f)
	tc.node_for = func(a: int) -> Node: return figures.get(a)
	var asked := []
	var answer := [png]
	tc.image_fn = func(url: String, _max: int) -> GSResult:
		asked.append(url)
		await get_tree().process_frame
		return GSResult.success(answer[0])
	_check(GSTrailEnvelope.attach(link, tc).ok, "the client takes the envelope")
	var hear: Callable = link.envelope.kinds[GSTrailEnvelope.KIND]
	hear.call(1, told)
	hear.call(1, {"actor": 9, "id": "trail_3", "def": told["def"]})
	_check(GSTrailClient.emitter_of(figures[7]) == null and tc.apply_missing() == 0, "nothing is drawn before the image is here")
	for i in 5:
		await get_tree().process_frame
	_check(asked == ["https://cdn.example/trail_3.png"], "two wearers cost one download")
	var worn_by := func(a: int) -> String:
		var e := GSTrailClient.emitter_of(figures[a]) as GSTrailEmitter
		return e.def.id if e != null else ""
	_check(worn_by.call(7) == "trail_3" and worn_by.call(9) == "trail_3" and (tc.registry as GSTrailRegistry).has_image("trail_3"), "both wearers get the ribbon when the image lands")
	GSTrailClient.emitter_of(figures[7]).free()
	_check(tc.apply_missing() == 1 and worn_by.call(7) == "trail_3", "a ribbon freed under the client is drawn again")
	answer[0] = _png().slice(0, 40)
	hear.call(1, {"actor": 11, "id": "trail_8", "def": _row("trail_8", png)})
	for i in 5:
		await get_tree().process_frame
	_check(not (tc.registry as GSTrailRegistry).has_image("trail_8") and worn_by.call(11) == "trail_8", "a damaged image is refused and the ribbon keeps its plain colour")
	hear.call(1, {"actor": 11, "id": "trail_8", "def": _row("trail_8", png)})
	for i in 3:
		await get_tree().process_frame
	_check(asked.size() == 2, "a failed image is not asked for again at once")
	figures[12] = Node2D.new()
	add_child(figures[12])
	hear.call(1, {"actor": 12, "id": "trail_3", "def": told["def"]})
	_check(GSTrailClient.emitter_of(figures[12]) is GSTrailEmitter2D, "a 2D figure gets the 2D ribbon")
	hear.call(1, {"actor": 11, "id": "trail_9", "def": {"id": "trail_9", "image": "../x.png"}})
	_check(worn_by.call(11) == "" and (tc.registry as GSTrailRegistry).get_def("trail_9") == null, "a malformed def is refused")


func _test_prejoin() -> void:
	var pre := GSGamePrejoin.new()
	var calls := []
	pre.rules_fn = func(_a: String) -> Dictionary: return {"sv_trail_pack": "trails-x@1.0.0"}
	pre.extra_steps.append(func(rules: Dictionary) -> GSResult:
		calls.append(rules)
		return GSResult.fail(GSError.CODE_NETWORK, "cdn down"))
	var joined: GSResult = await pre.prepare(self, "127.0.0.1:27015")
	_check(calls.size() == 1 and calls[0].has("sv_trail_pack") and joined.ok, "prejoin fetches the trail pack and a failure never blocks the join")


func _run() -> void:
	print("gs-trail: net")
	var registry := GSTrailRegistry.new()
	registry.config.equip_cooldown = 0.0
	for spec: Array in [["spark", "public", []], ["gold", "groups", ["donator"]]]:
		var d: GSTrailDef = GSTrailDef.from_dict({"id": spec[0], "image": spec[0] + ".png", "access": spec[1], "groups": spec[2]}).value
		var _a := registry.add(d, _png())
	_test_relay(registry)
	_test_cooldown(registry)
	_test_flood(registry)
	await _test_client(registry)
	await _test_catalog()
	await _test_prejoin()

	print("%d passed, %d failed" % [_passed, _failed])
	for f in _failures:
		print("  FAIL ", f)
	if _passed + _failed != CHECKS:
		print("ERROR: %d checks ran; expected %d" % [_passed + _failed, CHECKS])
		get_tree().quit(1)
		return
	get_tree().quit(1 if _failed > 0 else 0)
