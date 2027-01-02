class_name GSTrailRelay
extends RefCounted

## The server half of player trails: runs a client's equip request through gs-trail's GSTrailEquip (access rule, cooldown) and tells every peer the id now worn. A refused request is answered with the id still worn, so the client's view reverts. The server's record is the only truth.

const CHANNEL := "trail"
const NET_META := &"gs_trail_relay"

## The server-side record of who wears what.
var equip: GSTrailEquip
## func(peer_id: int) -> PackedStringArray: the groups the player is in (from the session or the backbone).
var groups_fn: Callable = Callable()
## func(peer_id: int) -> PackedStringArray: trail ids the backend says the player bought.
var entitlements_fn: Callable = Callable()

## func(actor: int, id: String, to_peer: int) -> void: replaces the net, so a host can carry trails on another channel (see GSTrailEnvelope). to_peer 0 is everyone.
var send_fn: Callable = Callable()
## How many requests a peer may make at once before the rest are dropped without an answer; 0 is unlimited.
var request_burst := 10
## Seconds for a peer to get one request back.
var request_refill_sec := 1.0
## peer -> requests left, and the [member GSTrailEquip.now_ms] they were counted at.
var _allowance: Dictionary[int, float] = {}
var _counted_at: Dictionary[int, int] = {}
var _net: GSNetManager = null
var _peers: Dictionary = {}


## Registers the type on [param net], answers requests and stores itself as [constant NET_META]. [param roster] (a GSGameRoster) calls add_peer and remove_peer as players come and go.
static func serve(net: GSNetManager, p_equip: GSTrailEquip, p_groups_fn: Callable = Callable(),
		p_entitlements_fn: Callable = Callable(), roster: Object = null) -> GSResult:
	var made := GSTrailMessage.register(net)
	if not made.ok:
		return made
	var relay := GSTrailRelay.new()
	relay._net = net
	relay.equip = p_equip
	relay.groups_fn = p_groups_fn
	relay.entitlements_fn = p_entitlements_fn
	var _on := net.messages.on(GSTrailMessage.NAME, relay._on_message)
	if roster != null and roster.has_method(&"follow"):
		roster.call(&"follow", relay)
	net.set_meta(NET_META, relay)
	return GSResult.success(relay)


## A relay with no net: set [member send_fn] (GSTrailEnvelope does) and feed it [method receive].
static func create(p_equip: GSTrailEquip, p_groups_fn: Callable = Callable(), p_entitlements_fn: Callable = Callable()) -> GSTrailRelay:
	var relay := GSTrailRelay.new()
	relay.equip = p_equip
	relay.groups_fn = p_groups_fn
	relay.entitlements_fn = p_entitlements_fn
	return relay


static func of(net: GSNetManager) -> GSTrailRelay:
	var relay: Variant = net.get_meta(NET_META, null) if net != null else null
	return relay as GSTrailRelay


## A player joined: tell them who wears what.
func add_peer(peer_id: int) -> void:
	_peers[peer_id] = true
	for other: int in _peers:
		var worn := String(equip.call(&"worn", other))
		if other != peer_id and not worn.is_empty():
			_send(other, worn, peer_id)


## A player left: forget their choice and tell everyone to drop the ribbon.
# hot-script: rules runs once per equip request or departure, never per tick
func remove_peer(peer_id: int) -> void:
	_peers.erase(peer_id)
	_allowance.erase(peer_id)
	_counted_at.erase(peer_id)
	equip.call(&"forget", peer_id)
	_send(peer_id, "", 0)


## Re-checks a player's trail after their groups or entitlements changed; true when it was taken off.
func revalidate(peer_id: int) -> bool:
	var dropped: bool = equip.call(&"revalidate", peer_id, _groups(peer_id), _entitlements(peer_id))
	if dropped:
		_send(peer_id, "", 0)
	return dropped


## The peers the relay knows, for a transport that broadcasts by sending to each.
func peers() -> Array:
	return _peers.keys()


## Whether [param peer] may wear [param id] on what the relay knows now; a refusal may be a purchase not yet seen.
func allows(peer: int, id: String) -> bool:
	if id.is_empty():
		return true
	var reg: Variant = equip.get(&"registry")
	return reg != null and (reg as GSTrailRegistry).may_equip(id, _groups(peer), _entitlements(peer)).ok


## Counts one request from [param peer] against its allowance; false when it has none left.
# hot-script: rules runs once per equip request or departure, never per tick
func _on_ask(peer: int) -> bool:
	if request_burst <= 0:
		return true
	var now: int = equip.now_ms.call()
	var back := (now - int(_counted_at.get(peer, now))) / maxf(request_refill_sec * 1000.0, 1.0)
	var left := minf(float(request_burst), float(_allowance.get(peer, float(request_burst))) + back)
	_allowance[peer] = left - 1.0 if left >= 1.0 else left
	_counted_at[peer] = now
	return left >= 1.0


## One request off the wire: over-limit ones are dropped unanswered, and [param refresh_fn] (may await) runs before a request that would be refused.
# hot-script: rules runs once per equip request or departure, never per tick
func request(peer: int, id: String, refresh_fn: Callable = Callable()) -> void:
	if not _on_ask(peer):
		return
	if refresh_fn.is_valid() and GSTrailMessage.valid_wire_id(id) and not allows(peer, id):
		await refresh_fn.call(peer, id)
	var _res := receive(peer, id, true)


## A client asked to wear [param id]; the answer goes out through the net or [member send_fn]. Returns the refusal, if any. [param counted] is true when [method request] already counted it.
# hot-script: rules runs once per equip request or departure, never per tick
func receive(peer: int, id: String, counted: bool = false) -> GSResult:
	if peer <= 0 or not GSTrailMessage.valid_wire_id(id) or not (counted or _on_ask(peer)):
		return GSResult.fail(GSError.CODE_INVALID, "bad or too many trail requests")
	var res: GSResult = equip.call(&"equip", peer, id, _groups(peer), _entitlements(peer))
	if res.ok:
		_send(peer, id, 0)
	else:
		GSLog.debug(CHANNEL, "equip refused", {"peer": peer, "id": id, "code": res.code()})
		_send(peer, String(equip.call(&"worn", peer)), peer)
	return res


func _on_message(message: GSNetMessage) -> void:
	var request := message as GSTrailMessage
	if request == null or request.sender_peer_id <= 0:
		return
	var _res := receive(request.sender_peer_id, request.id)


func _groups(peer_id: int) -> PackedStringArray:
	return groups_fn.call(peer_id) if groups_fn.is_valid() else PackedStringArray()


func _entitlements(peer_id: int) -> PackedStringArray:
	return entitlements_fn.call(peer_id) if entitlements_fn.is_valid() else PackedStringArray()


func _send(actor: int, id: String, to_peer: int) -> void:
	if send_fn.is_valid():
		send_fn.call(actor, id, to_peer)
		return
	if _net == null:
		return
	var m := GSTrailMessage.new()
	m.actor = actor
	m.id = id
	var sent := _net.send(m, to_peer)
	if not sent.ok:
		GSLog.debug(CHANNEL, "trail not sent", {"to": to_peer, "why": sent.error.message})
