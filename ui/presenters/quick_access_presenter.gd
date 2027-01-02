class_name QuickAccessPresenter
extends RefCounted
## 快捷入口数据：披露筛选与建筑显示文案集中在这里，按钮场景只绑定结果。

const QUICK_BUILDINGS := [
	"observatory", "projection_gate", "system_lab", "ascension_platform",
	"celestial_treasury", "training_arena", "divine_barrier",
]
const QUICK_KEYS := [
	"host", "observatory", "projection_gate", "system_lab",
	"ascension_platform", "celestial_treasury", "training_arena",
	"divine_barrier", "artifacts",
]

var _building_manager: Node = null
var _is_disclosed: Callable = Callable()

func setup(building_manager: Node, is_disclosed: Callable = Callable()) -> void:
	_building_manager = building_manager
	_is_disclosed = is_disclosed

func get_view_data(panel_available: bool) -> Dictionary:
	var buttons: Dictionary = {}
	var any_visible: bool = false
	for key in QUICK_KEYS:
		var disclosed: bool = panel_available
		if disclosed and _is_disclosed.is_valid():
			disclosed = bool(_is_disclosed.call(key))
		var state: Dictionary = _get_key_state(key, disclosed)
		state["visible"] = disclosed
		buttons[key] = state
		any_visible = any_visible or disclosed
	return {"visible": any_visible, "buttons": buttons}

func _get_key_state(key: String, disclosed: bool) -> Dictionary:
	if key == "host":
		return {"text": "宿主世界", "tooltip": "查看宿主旅程，多界时前往投射门选择", "icon": PixelTheme.texture("cel/quick/icon_host.png")}
	if key == "artifacts":
		return {"text": "神器收藏", "tooltip": "查看已领取神器", "icon": PixelTheme.texture("cel/quick/icon_artifacts.png")}
	if _building_manager == null:
		return {"text": "", "tooltip": "", "icon": null}
	var definition: BuildingDefinition = _building_manager.get_definition(key)
	if definition == null:
		return {"text": "", "tooltip": "", "icon": null}
	var built: bool = _building_manager.get_instance_by_building_id(key) != null
	return {
		"text": definition.display_name if built or not disclosed else "＋ " + definition.display_name,
		"tooltip": ("打开" if built else "前往建造") + definition.display_name,
		"icon": BuildingView.get_building_texture(key),
	}
