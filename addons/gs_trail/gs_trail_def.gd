class_name GSTrailDef
extends Resource

## One trail: an image, how wide and long-lived the ribbon is, and who may wear it.

const BLENDS := ["mix", "add", "mul"]
const ACCESS_PUBLIC := "public"
const ACCESS_GROUPS := "groups"

@export var id: String = ""
@export var title: String = ""
## File name inside the pack, png or webp.
@export var image: String = ""
@export var width: float = 0.4
@export var lifetime: float = 1.5
@export var color: Color = Color.WHITE
@export_enum("mix", "add", "mul") var blend: String = "mix"
@export_enum("public", "groups") var access: String = ACCESS_PUBLIC
@export var groups: PackedStringArray = PackedStringArray()
## Store points; 0 is free.
@export var price: int = 0
@export var credit: String = ""
## Rights record the upload form requires; the pack builder writes them into the pack's licence.json.
@export var licence: String = ""
@export var author: String = ""
@export var url: String = ""
## Where the image is downloaded from when the trail comes from a site's catalog instead of a pack; "" for a pack trail.
@export var image_url: String = ""
## Lower-case hex SHA-256 of the image at [member image_url], "" when the site gave none.
@export var sha256: String = ""


static func valid_id(s: String) -> bool:
	if s.is_empty() or s.length() > 32:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


## https, or http to this machine (a dev site): nothing else is ever downloaded.
static func valid_image_url(s: String) -> bool:
	if s.length() > 1024 or s.contains(" ") or s.contains("\n"):
		return false
	for scheme: String in ["https://", "http://127.0.0.1:", "http://127.0.0.1/", "http://localhost:", "http://localhost/"]:
		if s.begins_with(scheme) and s.length() > scheme.length():
			return true
	return false


## Builds a def from a parsed JSON dictionary, with every field checked.
static func from_dict(d: Dictionary, limits: Dictionary = {}) -> GSResult:
	var t := GSTrailDef.new()
	t.id = str(d.get("id", ""))
	if not valid_id(t.id):
		return GSResult.fail(GSError.CODE_INVALID, "trail id must be 1-32 chars of a-z, 0-9, _", t.id)
	t.title = str(d.get("title", t.id)).substr(0, 64)
	t.image = str(d.get("image", ""))
	var ext := t.image.get_extension().to_lower()
	if t.image != t.image.get_file() or t.image.begins_with(".") or not (ext == "png" or ext == "webp"):
		return GSResult.fail(GSError.CODE_INVALID, "trail image must be a plain png or webp file name", t.id)
	t.width = _number(d.get("width", t.width))
	t.lifetime = _number(d.get("lifetime", t.lifetime))
	var price := _number(d.get("price", 0))
	if not (is_finite(t.width) and is_finite(t.lifetime) and is_finite(price)):
		return GSResult.fail(GSError.CODE_INVALID, "trail width, lifetime and price must be numbers", t.id)
	var max_w: float = float(limits.get("max_width", 2.0))
	var max_l: float = float(limits.get("max_lifetime", 5.0))
	# A limit of 0 is unlimited, as in GSTrailConfig.
	if t.width <= 0.0 or (max_w > 0.0 and t.width > max_w) or t.lifetime <= 0.0 or (max_l > 0.0 and t.lifetime > max_l):
		return GSResult.fail(GSError.CODE_INVALID, "trail width or lifetime out of range", t.id)
	var col: Variant = d.get("color", "#ffffff")
	if col is String or col is StringName:
		if not Color.html_is_valid(str(col)):
			return GSResult.fail(GSError.CODE_INVALID, "trail color is not a hex colour", t.id)
		t.color = Color.html(str(col))
	t.blend = str(d.get("blend", "mix"))
	if not BLENDS.has(t.blend):
		return GSResult.fail(GSError.CODE_INVALID, "trail blend must be mix, add or mul", t.id)
	t.access = str(d.get("access", ACCESS_PUBLIC))
	if t.access != ACCESS_PUBLIC and t.access != ACCESS_GROUPS:
		return GSResult.fail(GSError.CODE_INVALID, "trail access must be public or groups", t.id)
	var listed: Variant = d.get("groups", [])
	if not (listed is Array or listed is PackedStringArray):
		return GSResult.fail(GSError.CODE_INVALID, "trail groups must be a list", t.id)
	for g: Variant in listed:
		t.groups.append(str(g))
	if t.access == ACCESS_GROUPS and t.groups.is_empty():
		return GSResult.fail(GSError.CODE_INVALID, "a groups trail needs at least one group", t.id)
	t.price = int(price)
	if t.price < 0:
		return GSResult.fail(GSError.CODE_INVALID, "trail price must not be negative", t.id)
	t.credit = str(d.get("credit", "")).substr(0, 200)
	t.licence = str(d.get("licence", "")).substr(0, 32)
	t.author = str(d.get("author", "")).substr(0, 100)
	t.url = str(d.get("url", "")).substr(0, 300)
	var remote := str(d.get("image_url", ""))
	if valid_image_url(remote):
		t.image_url = remote
		var sum := str(d.get("sha256", "")).to_lower()
		t.sha256 = sum if sum.length() == 64 and sum.is_valid_hex_number() else ""
	return GSResult.success(t)


## A number or the text of one; NAN for anything else.
static func _number(v: Variant) -> float:
	if v is float or v is int:
		return float(v)
	if (v is String or v is StringName) and str(v).is_valid_float():
		return str(v).to_float()
	return NAN


func to_dict() -> Dictionary:
	var out := {
		"id": id, "title": title, "image": image, "width": width, "lifetime": lifetime,
		"color": "#" + color.to_html(false), "blend": blend, "access": access,
		"groups": Array(groups), "price": price, "credit": credit,
		"licence": licence, "author": author, "url": url,
	}
	if not image_url.is_empty():
		out["image_url"] = image_url
		if not sha256.is_empty():
			out["sha256"] = sha256
	return out


## What a client needs to draw a catalog trail it has never heard of; empty for a pack trail, which the client already holds.
func wire() -> Dictionary:
	if image_url.is_empty():
		return {}
	var out := {"id": id, "image": image, "width": width, "lifetime": lifetime, "color": "#" + color.to_html(false), "blend": blend, "image_url": image_url}
	if not sha256.is_empty():
		out["sha256"] = sha256
	return out


func describe() -> String:
	return "%s (%s, %.2fm x %.1fs, %s%s, price %d)" % [id, image, width, lifetime, access, "" if groups.is_empty() else ":" + ",".join(groups), price]
