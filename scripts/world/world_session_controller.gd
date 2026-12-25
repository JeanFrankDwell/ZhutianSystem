extends Node
## WorldSessionController：世界会话与交互模式切换。
## 进入某世界 -> 该世界 interactive，其余已连接世界 observing；
## 返回主世界 -> 所有已连接世界 observing（继续后台成长，不暂停）。
## 挂在主场景 Main 下，节点名 WorldSessionController。

signal session_changed(world_id: String, in_world: bool)

@onready var world_manager: Node = get_node("../WorldManager")

var current_world_id: String = ""

func is_in_world() -> bool:
	return current_world_id != ""

func get_current_world() -> WorldInstance:
	if current_world_id == "":
		return null
	return world_manager.get_connected_world(current_world_id)

## 进入已连接世界；未连接 / 不存在的世界不可进入。
func enter_world(world_id: String) -> bool:
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null:
		return false
	for w in world_manager.get_connected_worlds():
		w.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	world.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
	current_world_id = world_id
	session_changed.emit(world_id, true)
	return true

## 返回主世界：所有已连接世界切换为观察型，世界时间照常推进。
func return_to_main_world() -> void:
	for w in world_manager.get_connected_worlds():
		w.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	var was_in_world: bool = current_world_id != ""
	current_world_id = ""
	if was_in_world:
		session_changed.emit("", false)

## 在当前已连接世界内切换被观察宿主；只允许真实已绑定、非竞争且未飞升的人物。
func request_focus_host(world_id: String, host_id: String) -> bool:
	if world_id == "" or host_id == "" or world_id != current_world_id:
		return false
	var world: WorldInstance = get_current_world()
	if world == null:
		return false
	var host: CharacterInstance = world.get_character(host_id)
	if host == null or host.system_id == "" or host.is_competitor or host.ascended:
		return false
	world.world_flags["focus_host"] = host.character_id
	return true

## 新游戏 / 迁移旧档：回到主世界。
func reset_state() -> void:
	current_world_id = ""
	for w in world_manager.get_connected_worlds():
		w.interaction_mode = WorldInstance.INTERACTION_OBSERVING

## 读档恢复会话：仅当存档世界仍处于已连接状态时恢复进入。
func restore_session(saved_world_id: String, emit_change: bool = true) -> void:
	current_world_id = ""
	for w in world_manager.get_connected_worlds():
		w.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	var restored_world: WorldInstance = world_manager.get_connected_world(saved_world_id) if saved_world_id != "" else null
	if restored_world != null:
		restored_world.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
		current_world_id = saved_world_id
	if emit_change:
		session_changed.emit(current_world_id, current_world_id != "")
