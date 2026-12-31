class_name MinimapSigns
extends RefCounted

## The teleporters' signs on the minimap, the shapes on the 3D ones: X for
## cross, + for ortho, a square with a dot for zone, on a dark plate that fills the
## tile. Drawn by a shader so they stay sharp on tiles only a few pixels wide.
## Owning peer only; it only draws, never sends RPCs.

## UV.y is 0..1 down the tile; UV.x is 0..1 across it plus the shape's number.
const SHAPES: Dictionary[String, int] = {TeleportPiece.CROSS: 0, TeleportPiece.ORTHO: 1, TeleportPiece.ZONE: 2}

const SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform vec3 plate = vec3(0.05, 0.03, 0.09);
void fragment() {
	int shape = int(floor(UV.x));
	vec2 p = abs(vec2(fract(UV.x), UV.y) - 0.5);
	float d;
	if (shape == 0) {
		d = abs(p.x - p.y) * 0.7071 - 0.125;
	} else if (shape == 1) {
		d = min(p.x, p.y) - 0.16;
	} else {
		float box = max(p.x, p.y);
		d = min(0.34 - box, box - 0.13);
	}
	float soft = 0.5 * fwidth(UV.y);
	COLOR = vec4(mix(COLOR.rgb, plate, smoothstep(-soft, soft, d)), COLOR.a);
}
"""

static var _material: ShaderMaterial


## The layer that calls draw_sign must have this material.
static func material() -> ShaderMaterial:
	if _material == null:
		var shader := Shader.new()
		shader.code = SHADER
		_material = ShaderMaterial.new()
		_material.shader = shader
	return _material


static func draw_sign(canvas: CanvasItem, tile: Rect2, kind: String, color: Color) -> void:
	var left := float(SHAPES[kind])
	# Just inside, so the right edge doesn't round into the next shape.
	var right := left + 0.999
	canvas.draw_polygon(
		PackedVector2Array(
			[tile.position, Vector2(tile.end.x, tile.position.y), tile.end, Vector2(tile.position.x, tile.end.y)]
		),
		PackedColorArray([color]),
		PackedVector2Array([Vector2(left, 0), Vector2(right, 0), Vector2(right, 1), Vector2(left, 1)])
	)
