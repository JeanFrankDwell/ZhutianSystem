extends SceneTree
## 在 dist/check 的独立项目运行，仅加载 Chrome 导出的测试副本。

const ASSETS := {
	"observatory": {
		"image_size": Vector2i(672, 755),
		"footprint": 2.0,
		"depth": 2.0,
		"min_height": 1.3,
		"animation": "ArmillaryTurn",
		"opaque": Vector2i(336, 530),
	},
	"projection_gate": {
		"image_size": Vector2i(672, 615),
		"footprint": 2.0,
		"depth": 2.0,
		"min_height": 1.3,
		"animation": "VortexTurn",
		"opaque": Vector2i(336, 390),
	},
	"system_lab": {
		"image_size": Vector2i(840, 805),
		"footprint": 3.0,
		"depth": 2.0,
		"min_height": 1.3,
		"animation": "ScrollsTurn",
		"opaque": Vector2i(420, 540),
	},
	"ascension_platform": {
		"image_size": Vector2i(672, 650),
		"footprint": 2.0,
		"depth": 2.0,
		"min_height": 1.3,
		"animation": "LightShaftsTurn",
		"opaque": Vector2i(336, 425),
	},
	"celestial_treasury": {
		"image_size": Vector2i(672, 660),
		"footprint": 2.0,
		"depth": 2.0,
		"min_height": 1.3,
		"animation": "CoinsTurn",
		"opaque": Vector2i(336, 435),
	},
	"training_arena": {
		"image_size": Vector2i(1008, 780),
		"footprint": 3.0,
		"depth": 3.0,
		"min_height": 1.3,
		"animation": "BattleSealTurn",
		"opaque": Vector2i(504, 475),
	},
	"divine_barrier": {
		"image_size": Vector2i(672, 575),
		"footprint": 2.0,
		"depth": 2.0,
		"min_height": 1.3,
		"animation": "WardTurn",
		"opaque": Vector2i(336, 350),
	},
	"island": {
		"image_size": Vector2i(2176, 2048),
		"footprint": 12.0,
		"min_height": 10.0,
		"animation": "JadeTurn",
		"opaque": Vector2i(1088, 928),
	},
	"main_temple": {
		"image_size": Vector2i(1008, 980),
		"footprint": 3.0,
		"min_height": 2.0,
		"animation": "HaloTurn",
		"opaque": Vector2i(504, 505),
	},
	"faith_furnace": {
		"image_size": Vector2i(672, 615),
		"footprint": 2.0,
		"min_height": 1.5,
		"animation": "FlameTurn",
		"opaque": Vector2i(336, 340),
	},
}

func _initialize() -> void:
	call_deferred("_check_import")

func _check_import() -> void:
	var valid := true
	for building_id in ASSETS:
		valid = _check_building(building_id, ASSETS[building_id]) and valid
	if not valid:
		push_error("贴图透明度、画风导入、模型占地或动画导入异常")
	quit(0 if valid else 1)

func _check_building(building_id: String, spec: Dictionary) -> bool:
	var texture := load("res://%s.png" % building_id) as Texture2D
	var packed := load("res://%s.glb" % building_id) as PackedScene
	if texture == null or packed == null:
		push_error("无法载入 " + building_id)
		return false
	var image := texture.get_image()
	var model := packed.instantiate() as Node3D
	if image == null or model == null:
		push_error("无法实例化导入资源 " + building_id)
		return false
	root.add_child(model)
	var merged := AABB()
	var count := 0
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var bounds := mesh.global_transform * mesh.get_aabb()
		merged = bounds if count == 0 else merged.merge(bounds)
		count += 1
	var anim := model.find_children("*", "AnimationPlayer", true, false)
	var expected_size: Vector2i = spec.image_size
	var opaque: Vector2i = spec.opaque
	var footprint: float = spec.footprint
	var valid := image.get_width() == expected_size.x and image.get_height() == expected_size.y
	valid = valid and image.get_pixel(0, 0).a == 0.0
	valid = valid and image.get_pixel(expected_size.x - 1, expected_size.y - 1).a == 0.0
	valid = valid and image.get_pixel(opaque.x, opaque.y).a > 0.9
	valid = valid and count > 0
	if building_id == "island":
		var floor_mesh := model.find_child("Courtyard_stone", true, false) as MeshInstance3D
		if floor_mesh == null:
			model.free()
			return false
		var floor_bounds := floor_mesh.global_transform * floor_mesh.get_aabb()
		valid = valid and absf(floor_bounds.end.y) < 0.001
		valid = valid and absf(floor_bounds.size.x - footprint) < 0.02
		valid = valid and absf(floor_bounds.size.z - footprint) < 0.02
		valid = valid and merged.position.y < -8.0 and model.find_child("MainTemple", true, false) == null
	else:
		valid = valid and absf(merged.size.x - footprint) < 0.001
		valid = valid and absf(merged.size.z - float(spec.get("depth", footprint))) < 0.001
		valid = valid and absf(merged.position.y) < 0.001
	valid = valid and merged.size.y > float(spec.min_height)
	valid = valid and not anim.is_empty() and anim[0].has_animation(str(spec.animation))
	print(building_id.to_upper(), " PNG ", texture.get_size(), " / meshes ", count,
		" / bounds ", merged, " / animation ", anim.size(), " / valid ", valid)
	# 两种画风导出物均须被 Godot 作为透明贴图真实导入。
	for style_name in ["animation", "cel"]:
		var path := "res://styles/%s-%s.png" % [building_id, style_name]
		var styled := load(path) as Texture2D
		if styled == null:
			valid = false
			push_error("无法载入画风贴图 " + path)
			continue
		var style_image := styled.get_image()
		var style_ok := style_image.get_width() == expected_size.x and style_image.get_height() == expected_size.y
		style_ok = style_ok and style_image.get_pixel(0, 0).a == 0.0
		style_ok = style_ok and style_image.get_pixel(expected_size.x - 1, expected_size.y - 1).a == 0.0
		style_ok = style_ok and style_image.get_pixel(opaque.x, opaque.y).a > 0.9
		var content := style_image.get_used_rect()
		style_ok = style_ok and content.position.x > 0 and content.position.y > 0
		style_ok = style_ok and content.end.x < expected_size.x and content.end.y < expected_size.y
		print("STYLE ", building_id, " ", style_name, " ", styled.get_size(),
			" centerAlpha=", style_image.get_pixel(opaque.x, opaque.y).a)
		valid = valid and style_ok
	model.free()
	return valid
