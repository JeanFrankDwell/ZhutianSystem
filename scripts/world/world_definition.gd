class_name WorldDefinition
extends RefCounted
## 世界模板（静态配置，来自 data/worlds.json）。与运行时 WorldInstance 分离。

var template_id: String = ""
var display_name: String = ""
var stars: int = 1
var description: String = ""
var name_pool: Dictionary = {}
var cultivation_system: Dictionary = {}
var realm_definitions: Array = []
var faction_templates: Array = []
var region_templates: Array = []
var character_templates: Dictionary = {}
var resource_definitions: Dictionary = {}
var event_templates: Dictionary = {}
var template_traits: Dictionary = {}

static func from_dict(data: Dictionary) -> WorldDefinition:
	var def := WorldDefinition.new()
	def.template_id = str(data.get("template_id", ""))
	def.display_name = str(data.get("name", def.template_id))
	def.stars = maxi(1, int(data.get("stars", 1)))
	def.description = str(data.get("description", ""))
	def.name_pool = _dict_or_empty(data.get("name_pool", {}))
	def.cultivation_system = _dict_or_empty(data.get("cultivation_system", {}))
	def.realm_definitions = _array_or_empty(data.get("realm_definitions", []))
	# 老模板只列出前四境，高星实例继续沿用公共境界表。
	var common := StarConfig.get_realm_definitions()
	for index in range(def.realm_definitions.size(), common.size()):
		def.realm_definitions.append(common[index].duplicate(true))
	def.faction_templates = _array_or_empty(data.get("faction_templates", []))
	def.region_templates = _array_or_empty(data.get("region_templates", []))
	def.character_templates = _dict_or_empty(data.get("character_templates", {}))
	def.resource_definitions = _dict_or_empty(data.get("resource_definitions", {}))
	def.event_templates = _dict_or_empty(data.get("event_templates", {}))
	def.template_traits = _dict_or_empty(data.get("template_traits", {}))
	return def

## 返回应用了指定修行体系境界表的模板副本，不修改静态基础模板。
func with_cultivation_path(path_id: String) -> WorldDefinition:
	var sys: Dictionary = StarConfig.get_cultivation_system(path_id)
	if sys.is_empty():
		return self
	var def := WorldDefinition.new()
	def.template_id = template_id
	def.display_name = display_name
	def.stars = stars
	def.description = description
	def.name_pool = name_pool.duplicate(true)
	def.cultivation_system = {
		"id": str(sys.get("id", path_id)),
		"name": str(sys.get("name", "灵脉修真")),
		"energy_name": str(sys.get("energy_name", "灵气")),
		"resource_name": str(sys.get("resource_name", "修为")),
		"description": str(sys.get("description", "")),
	}
	var realm_raw = sys.get("realm_definitions", [])
	def.realm_definitions = (realm_raw as Array).duplicate(true) if typeof(realm_raw) == TYPE_ARRAY else []
	def.faction_templates = faction_templates.duplicate(true)
	def.region_templates = region_templates.duplicate(true)
	def.character_templates = character_templates.duplicate(true)
	def.resource_definitions = resource_definitions.duplicate(true)
	def.event_templates = event_templates.duplicate(true)
	def.template_traits = template_traits.duplicate(true)
	return def

func get_template_traits() -> Dictionary:
	return template_traits

static func _dict_or_empty(value) -> Dictionary:
	return value.duplicate(true) if typeof(value) == TYPE_DICTIONARY else {}

static func _array_or_empty(value) -> Array:
	return value.duplicate(true) if typeof(value) == TYPE_ARRAY else []

func get_region(region_id: String) -> Dictionary:
	for region in region_templates:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("region_id", "")) == region_id:
			return region
	return {}

func get_faction(faction_id: String) -> Dictionary:
	for faction in faction_templates:
		if typeof(faction) == TYPE_DICTIONARY and str(faction.get("faction_id", "")) == faction_id:
			return faction
	return {}

func get_realm(realm_index: int) -> Dictionary:
	if realm_index < 0 or realm_index >= realm_definitions.size():
		return {}
	return realm_definitions[realm_index] if typeof(realm_definitions[realm_index]) == TYPE_DICTIONARY else {}

func get_realm_name(realm_index: int) -> String:
	var realm: Dictionary = get_realm(realm_index)
	return str(realm.get("name", "未知境界"))

func get_realm_required_progress(realm_index: int) -> int:
	var realm: Dictionary = get_realm(realm_index)
	return maxi(1, int(realm.get("required_progress", 100)))

func is_last_realm(realm_index: int) -> bool:
	return realm_index >= realm_definitions.size() - 1

func get_resource_definition(resource_id: String) -> Dictionary:
	var resource = resource_definitions.get(resource_id, {})
	if typeof(resource) == TYPE_DICTIONARY and not resource.is_empty():
		return resource
	return ItemCatalog.get_definition(resource_id)

func get_resource_name(resource_id: String) -> String:
	var resource: Dictionary = get_resource_definition(resource_id)
	if not resource.is_empty():
		return str(resource.get("name", resource_id))
	return resource_id

func get_event_template(event_type: String) -> String:
	return str(event_templates.get(event_type, ""))
