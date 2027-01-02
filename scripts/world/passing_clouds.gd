extends Node2D
## 岛面坐标以等距视图的水平像素为单位，云和影共享同一条风道。
const LANES := [Vector3(0.408, 116, 132), Vector3(0.26, -95, 160), Vector3(0.88, 55, 140)]
const SHADER := preload("res://scripts/world/passing_cloud.gdshader")
var clouds: Array[ColorRect] = []
var shadows: Array[ColorRect] = []
var elapsed := 0.0

func _ready() -> void:
	position = GridUtils.get_map_center_local()
	for i in LANES.size():
		var width := 165.0 - i * 24.0
		shadows.append(_patch("Shadow%d" % i, Vector2(width * 1.32, width * 0.56), true))
		clouds.append(_patch("Cloud%d" % i, Vector2(width, width * 0.52), false))

func _patch(label: String, extent: Vector2, shade: bool) -> ColorRect:
	var patch := ColorRect.new()
	patch.name = label
	patch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	patch.size = extent
	patch.z_index = -1 if shade else 1
	var paint := ShaderMaterial.new()
	paint.shader = SHADER
	paint.set_shader_parameter("shade", shade)
	paint.set_shader_parameter("shape", float(clouds.size()))
	patch.material = paint
	add_child(patch)
	return patch

func advance(delta: float, source: Vector3, yaw: float, tint: Color) -> void:
	elapsed += delta
	var sun := Vector2(source.x - source.z, source.x + source.z) / sqrt(2.0)
	var angle := deg_to_rad(yaw)
	for i in LANES.size():
		var lane: Vector3 = LANES[i]
		var phase := fposmod(lane.x + elapsed / 115.0, 1.0)
		var wind := Vector2((phase - 0.5) * 1900.0, lane.y + 38.0 * sin(phase * TAU))
		var ground := wind.rotated(angle)
		var shadow := (wind - sun * lane.z / source.y).rotated(angle)
		var cloud := clouds[i]
		var shade := shadows[i]
		cloud.position = Vector2(ground.x, ground.y * 0.5 - lane.z * 0.866) - cloud.size * 0.5
		var center := Vector2(shadow.x, shadow.y * 0.5)
		shade.position = center - shade.size * 0.5
		var fade := 1.0 - smoothstep(465.0, 740.0, wind.length())
		cloud.visible = fade > 0.0
		shade.visible = cloud.visible and shadow.length() < 560.0
		cloud.modulate = Color(tint, fade * 0.78)
		cloud.material.set_shader_parameter("sun_x", sun.rotated(angle).x)
		shade.modulate.a = fade * (0.10 + 0.19 * tint.r)
		shade.material.set_shader_parameter("center", center)
		shade.material.set_shader_parameter("extent", shade.size)