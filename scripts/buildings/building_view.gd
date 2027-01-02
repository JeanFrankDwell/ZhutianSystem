class_name BuildingView
extends Node2D
## 正式建筑只同步占地中心和选中状态。仅建造、移动预览绘制贴图。

const BUILDING_SPRITE_ROOT := "res://assets/buildings"

static var _tex_cache: Dictionary = {}

static func get_building_texture(p_building_id: String) -> Texture2D:
	if p_building_id == "":
		return null
	if _tex_cache.has(p_building_id):
		return _tex_cache[p_building_id] as Texture2D
	var res_path: String = "%s/%s.png" % [BUILDING_SPRITE_ROOT, p_building_id]
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	_tex_cache[p_building_id] = tex
	return tex

# 实例 ID（正式建筑）或空字符串（建造/移动预览）
var instance_id: String = ""
# 建筑类型 ID（视觉绘制用，从定义/实例同步）
var building_id: String = ""
# 占地尺寸（格）
var footprint_size: Vector2i = Vector2i.ONE
# 是否为建造/移动预览（预览不创建正式实例）
var is_preview: bool = false
# 是否被选中
var is_selected: bool = false

var _manager: Node = null

## 绑定正式建筑实例。
func bind(p_instance_id: String, manager: Node) -> void:
	instance_id = p_instance_id
	_manager = manager
	is_preview = false
	sync_from_instance()

## 设置为建造/移动预览（不创建正式实例，等级按 1 级预览）。
func setup_preview(p_building_id: String, size: Vector2i) -> void:
	instance_id = ""
	_manager = null
	is_preview = true
	building_id = p_building_id
	footprint_size = size
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	queue_redraw()

## 从建筑实例同步位置、类型、尺寸；这是视觉层与数据层唯一的同步入口。
func sync_from_instance() -> void:
	if is_preview or _manager == null:
		return
	var inst: BuildingInstance = _manager.get_building(instance_id)
	if inst == null:
		visible = false
		return
	visible = true
	building_id = inst.building_id
	footprint_size = inst.size if inst.size != Vector2i.ZERO else Vector2i.ONE
	position = GridUtils.get_footprint_center(inst.grid_position, inst.size)

func set_selected(selected: bool) -> void:
	is_selected = selected

func _draw() -> void:
	if not is_preview:
		return
	var tex := get_building_texture(building_id)
	if tex == null:
		# 缺图时仍显示占地范围。
		var half := Vector2(GridUtils.tile_width, GridUtils.tile_height) * (footprint_size.x + footprint_size.y) * 0.25
		draw_colored_polygon(PackedVector2Array([Vector2.UP * half.y, Vector2.RIGHT * half.x,
				Vector2.DOWN * half.y, Vector2.LEFT * half.x]), Color.WHITE)
		return
	var hh := float(footprint_size.x + footprint_size.y) * GridUtils.tile_height * 0.25
	var bottom_pad := 12.0 if building_id == "main_temple" else 8.0
	var draw_size := tex.get_size() / 5.0
	var dst := Rect2(Vector2(-draw_size.x * 0.5, hh + bottom_pad - draw_size.y), draw_size)
	draw_texture_rect(tex, dst, false, Color("dce5f4"))
