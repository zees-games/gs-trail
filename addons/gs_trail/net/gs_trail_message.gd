class_name GSTrailMessage
extends GSNetMessage

## A player's equipped trail id. A client asks (id, "" to take it off); the server checks and tells everyone (actor, id). Only the id travels: the image comes in the server's trail pack. GameSpice Sim names, writes, reads and checks it (game_wire.rs).

const NAME := &"trail.equip"
const MAX_ID := 32

## The peer wearing it; the server writes it, a client's request leaves it 0.
var actor: int = 0
var id: String = ""


## An id as it may travel: empty (take it off) or up to [constant MAX_ID] of a-z, 0-9, _.
static func valid_wire_id(p_id: String) -> bool:
	return GSSimTrailClient.wire_id_ok(p_id)


## Registers the type on [param net]'s manager: call on both ends, before the schema is sealed. Idempotent.
static func register(net: GSNetManager) -> GSResult:
	if net.messages.type_names().has(String(NAME)):
		return GSResult.success(true)
	return net.messages.register(NAME, GSTrailMessage, GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.BOTH, false)
