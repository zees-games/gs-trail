class_name GSTrailPreview
extends GSSimTrailPreviewNode

## A trail drawn live on a looping path: the same [GSTrailRibbon.strip] maths as in the world, flattened to the screen, so a store card shows what a player will wear.

## Pixels per metre of ribbon width.
const PX_PER_M := 46.0
const SAMPLES := 48

var texture: Texture2D = null
var color: Color = Color.WHITE
var width_m: float = 0.4
var lifetime: float = 1.5
var blend: String = "mix"
## Advances the path; a shot sets it and turns [member playing] off for a still.
var t: float = 0.0
var playing: bool = true
## A dimmed card for a trail the player cannot wear yet.
var dim: bool = false


## Takes a def and the texture its pack image makes (null draws the colour only).
func show_trail(def: GSTrailDef, tex: Texture2D) -> void:
	texture = tex
	color = def.color if def != null else Color.WHITE
	width_m = def.width if def != null else 0.4
	lifetime = def.lifetime if def != null else 1.5
	blend = def.blend if def != null else "mix"
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = {"add": CanvasItemMaterial.BLEND_MODE_ADD, "mul": CanvasItemMaterial.BLEND_MODE_MUL}.get(blend, CanvasItemMaterial.BLEND_MODE_MIX)
	material = mat
	queue_redraw()
