class_name ItemCatalog
extends RefCounted
## 全局道具/丹药/符箓/功法/法宝目录。世界模板会自动合并此目录，所有持有物统一提供战力加成。

const CONFIG_PATH := "res://data/items.json"
static var _cfg_cache: Dictionary = {}

static func reload_config() -> void:
	_cfg_cache = {}

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) if FileAccess.file_exists(CONFIG_PATH) else null
		_cfg_cache = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _cfg_cache

static func get_definitions() -> Array:
	var raw = get_config().get("items", [])
	return raw if typeof(raw) == TYPE_ARRAY else []

static func get_definition(item_id: String) -> Dictionary:
	for raw in get_definitions():
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("id", "")) == item_id:
			return raw
	return {}

static func get_resource_definitions() -> Dictionary:
	var out: Dictionary = {}
	for raw in get_definitions():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item_id: String = str(raw.get("id", ""))
		if item_id == "":
			continue
		var def: Dictionary = raw.duplicate(true)
		def["name"] = str(def.get("name", item_id))
		def["description"] = str(def.get("description", ""))
		if not def.has("starts_with_range"):
			def["starts_with_range"] = [0, 0]
		out[item_id] = def
	return out

static func get_name(item_id: String, template = null) -> String:
	if template != null and template.has_method("get_resource_name"):
		var from_template: String = str(template.get_resource_name(item_id))
		if from_template != "":
			return from_template
	var def: Dictionary = get_definition(item_id)
	return str(def.get("name", item_id))

static func get_category(item_id: String) -> String:
	return str(get_definition(item_id).get("category", "道具"))

static func get_rarity(item_id: String) -> String:
	return str(get_definition(item_id).get("rarity", "凡品"))

static func get_rarity_color(rarity: String) -> String:
	return str({
		"凡品": "#c7ced8", "下品": "#9fd8ff", "中品": "#7fe7a3",
		"上品": "#ffd76a", "珍品": "#ff9b5c", "极品": "#ff6ad5"
	}.get(rarity, "#c7ced8"))

static func get_rarity_ink(item_id: String) -> Color:
	return Color(get_rarity_color(get_rarity(item_id)))

static func get_power_bonus(item_id: String) -> int:
	return maxi(0, int(get_definition(item_id).get("power_bonus", 0)))

static func get_inventory_power_bonus(inventory: Dictionary) -> int:
	var total: int = 0
	for raw_id in inventory:
		var count: int = int(inventory.get(raw_id, 0))
		if count <= 0:
			continue
		var def: Dictionary = get_definition(str(raw_id))
		if def.is_empty():
			continue
		var per_item: int = maxi(0, int(def.get("power_bonus", 0)))
		if per_item <= 0:
			continue
		var stack_limit: int = maxi(1, int(def.get("stack_power_limit", 1)))
		total += mini(count, stack_limit) * per_item
	return total

static func get_inventory_entry_count(inventory: Dictionary) -> int:
	var n: int = 0
	for raw_id in inventory:
		if int(inventory.get(raw_id, 0)) > 0:
			n += 1
	return n

static func format_inventory_summary(inventory: Dictionary, template = null, max_entries: int = 10) -> String:
	var entries: Array = []
	for raw_id in inventory:
		var count: int = int(inventory.get(raw_id, 0))
		if count <= 0:
			continue
		var item_id: String = str(raw_id)
		entries.append({"id": item_id, "count": count, "name": get_name(item_id, template), "power": get_power_bonus(item_id)})
	entries.sort_custom(func(a, b):
		var pa: int = int(a.get("power", 0)) * int(a.get("count", 0))
		var pb: int = int(b.get("power", 0)) * int(b.get("count", 0))
		if pa == pb:
			return str(a.get("name", "")) < str(b.get("name", ""))
		return pa > pb
	)
	var parts: Array[String] = []
	for i in range(mini(max_entries, entries.size())):
		var e: Dictionary = entries[i]
		parts.append("%s×%d" % [str(e.get("name", "")), int(e.get("count", 0))])
	if entries.size() > max_entries:
		parts.append("等 %d 类" % entries.size())
	return "、".join(parts)

static func format_inventory_lines(inventory: Dictionary, template = null, max_entries: int = 12) -> Array[String]:
	var entries: Array = []
	for raw_id in inventory:
		var count: int = int(inventory.get(raw_id, 0))
		if count <= 0:
			continue
		var item_id: String = str(raw_id)
		var power: int = get_power_bonus(item_id)
		entries.append({"id": item_id, "count": count, "name": get_name(item_id, template), "power": power, "category": get_category(item_id), "rarity": get_rarity(item_id)})
	entries.sort_custom(func(a, b):
		var pa: int = int(a.get("power", 0))
		var pb: int = int(b.get("power", 0))
		if pa == pb:
			return str(a.get("name", "")) < str(b.get("name", ""))
		return pa > pb
	)
	var lines: Array[String] = []
	for i in range(mini(max_entries, entries.size())):
		var e: Dictionary = entries[i]
		var bonus_text: String = " +%d 战力" % int(e.get("power", 0)) if int(e.get("power", 0)) > 0 else ""
		lines.append("[%s·%s] %s ×%d%s" % [str(e.get("category", "道具")), str(e.get("rarity", "凡品")), str(e.get("name", "")), int(e.get("count", 0)), bonus_text])
	if entries.size() > max_entries:
		lines.append("……另有 %d 类物品" % (entries.size() - max_entries))
	return lines

static func format_inventory_bbcode(inventory: Dictionary, template = null, max_entries: int = 14) -> String:
	var entries: Array = []
	for raw_id in inventory:
		var count: int = int(inventory.get(raw_id, 0))
		if count <= 0:
			continue
		var item_id: String = str(raw_id)
		entries.append({
			"id": item_id, "count": count, "name": get_name(item_id, template),
			"power": get_power_bonus(item_id), "category": get_category(item_id),
			"rarity": get_rarity(item_id), "color": get_rarity_color(get_rarity(item_id)),
		})
	entries.sort_custom(func(a, b):
		var pa: int = int(a.get("power", 0))
		var pb: int = int(b.get("power", 0))
		if pa == pb:
			return str(a.get("name", "")) < str(b.get("name", ""))
		return pa > pb
	)
	if entries.is_empty():
		return "[color=#8f9aa8]空[/color]"
	var lines: Array[String] = []
	for i in range(mini(max_entries, entries.size())):
		var e: Dictionary = entries[i]
		var bonus_text: String = "  [color=#d6c38a]战力 +%d[/color]" % int(e.get("power", 0)) if int(e.get("power", 0)) > 0 else ""
		lines.append("[color=%s]【%s·%s】%s ×%d[/color]%s" % [
			str(e.get("color", "#c7ced8")), str(e.get("category", "道具")), str(e.get("rarity", "凡品")),
			str(e.get("name", "")), int(e.get("count", 0)), bonus_text,
		])
	if entries.size() > max_entries:
		lines.append("[color=#8f9aa8]……另有 %d 类物品[/color]" % (entries.size() - max_entries))
	return "\n".join(lines)

static func _pool(pool_name: String) -> Array:
	var pools = get_config().get("starter_pools", {})
	var raw = pools.get(pool_name, []) if typeof(pools) == TYPE_DICTIONARY else []
	if typeof(raw) != TYPE_ARRAY or raw.is_empty():
		var drop = get_config().get("drop_pools", {})
		raw = drop.get(pool_name, []) if typeof(drop) == TYPE_DICTIONARY else []
	return raw if typeof(raw) == TYPE_ARRAY else []

static func _seed_from(text: String) -> int:
	var value: int = int(hash(text)) & 0x7FFFFFFF
	return value if value != 0 else 1

static func roll_drop(pool_name: String, seed_value: int) -> String:
	var pool: Array = _pool(pool_name)
	if pool.is_empty():
		return ""
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed_value) if seed_value != 0 else 1
	return str(pool[rng.randi_range(0, pool.size() - 1)])

## 在原有随机序列之外独立发放初始道具，确保生成结果可复现且不改变旧种子序列。
static func grant_starter_items(world, characters: Array) -> void:
	if world == null:
		return
	var common: Array = _pool("common")
	var rare: Array = _pool("rare")
	if common.is_empty() and rare.is_empty():
		return
	for c in characters:
		if c == null or not c.has_method("add_item"):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = _seed_from("%s|%s|starter_items|%d" % [world.world_id, c.character_id, int(world.seed)])
		var roll: float = rng.randf()
		if roll > 0.92:
			continue
		var pool: Array = common
		if roll < 0.30 and not rare.is_empty():
			pool = rare
		elif common.is_empty():
			pool = rare
		if pool.is_empty():
			continue
		var item_id: String = str(pool[rng.randi_range(0, pool.size() - 1)])
		c.add_item(item_id, 1)
		if rng.randf() < 0.22:
			var second_pool: Array = rare if pool == common and not rare.is_empty() and rng.randf() < 0.18 else common
			if not second_pool.is_empty():
				var second_id: String = str(second_pool[rng.randi_range(0, second_pool.size() - 1)])
				if second_id != "":
					c.add_item(second_id, 1)
