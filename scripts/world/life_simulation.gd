class_name LifeSimulation
extends RefCounted
## 人生模拟：年龄增长、人生阶段、寿元、突破延寿、自然死亡、死亡事件与关系变化。
## 年龄由世界时间与 birth_world_day 推导（默认 360 日/年），不依赖真实时间。
## 配置来源：data/life.json。

const CONFIG_PATH := "res://data/life.json"
static var _config_cache: Dictionary = {}

static func get_config() -> Dictionary:
	if _config_cache.is_empty():
		_config_cache = _load_json(CONFIG_PATH, {})
	return _config_cache

static func reload_config() -> void:
	_config_cache = _load_json(CONFIG_PATH, {})

static func _load_json(path: String, fallback) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed != null else fallback

static func days_per_year() -> int:
	return maxi(1, int(get_config().get("days_per_year", CharacterInstance.DEFAULT_DAYS_PER_YEAR)))

static func base_lifespan_days(realm_index: int) -> int:
	var cfg: Dictionary = get_config()
	var years_list = cfg.get("base_lifespan_years", null)
	var years: int = 0
	if typeof(years_list) == TYPE_ARRAY and years_list.size() > 0:
		years = int(years_list[clampi(realm_index, 0, years_list.size() - 1)])
	else:
		years = CharacterInstance.BASE_LIFESPAN_YEARS[clampi(realm_index, 0, CharacterInstance.BASE_LIFESPAN_YEARS.size() - 1)]
	return maxi(1, years) * days_per_year()

static func stage_name_from_age(age_years: int) -> String:
	var stages = get_config().get("life_stages", [])
	for st in stages:
		if typeof(st) == TYPE_DICTIONARY and age_years <= int(st.get("max_age", 999)):
			return str(st.get("name", st.get("id", "")))
	return ""

static func stage_id_from_age(age_years: int) -> String:
	var stages = get_config().get("life_stages", [])
	for st in stages:
		if typeof(st) == TYPE_DICTIONARY and age_years <= int(st.get("max_age", 999)):
			return str(st.get("id", CharacterInstance.compute_life_stage(age_years)))
	return CharacterInstance.compute_life_stage(age_years)

static func get_life_stage_label(character) -> String:
	if character == null:
		return ""
	var s := stage_name_from_age(int(character.age))
	return s if s != "" else str(character.life_stage)

static func _next_life_event_day(character, world_time: int, dpy: int) -> int:
	var birth: int = int(character.birth_world_day)
	var next_birthday: int = birth + (int(character.age) + 1) * dpy
	var next_death: int = birth + int(character.lifespan)
	var next_day: int = mini(next_birthday, next_death)
	var stages = get_config().get("life_stages", [])
	if typeof(stages) == TYPE_ARRAY:
		for st in stages:
			if typeof(st) != TYPE_DICTIONARY:
				continue
			var max_age: int = int(st.get("max_age", 999))
			if int(character.age) <= max_age and max_age < 999:
				next_day = mini(next_day, birth + (max_age + 1) * dpy)
				break
	return next_day

## 世界日推进时调用：更新年龄/阶段、检查寿元、处理自然死亡。
## ctx 可包含 event_manager / system_manager / quest_manager / memory_manager。
## 性能：按人物下次生日/寿元终点/阶段边界调度检查，避免每日全量重算年龄。
static func on_world_day(world, ctx: Dictionary = {}) -> Array:
	var deaths: Array = []
	if world == null:
		return deaths
	var world_time: int = int(world.world_time)
	var dpy := days_per_year()
	var chars: Array = world.characters
	for idx in range(chars.size()):
		var c = chars[idx]
		if not (c is CharacterInstance) or not c.alive:
			continue
		if c.ascended:
			continue
		var next_check: int = int(c._next_life_check_day)
		if next_check >= 0 and world_time < next_check:
			continue
		ensure_character_life(world, c)
		var new_age: int = c.get_age_years(world_time, dpy)
		if new_age > c.age:
			var old_stage: String = c.life_stage
			c.age = new_age
			c.life_stage = stage_id_from_age(new_age)
			if c.life_stage != old_stage:
				c.personal_history.append({"world_day": world_time, "type": "life_stage_changed", "from": old_stage, "to": c.life_stage, "text": "进入人生阶段：%s" % get_life_stage_label(c)})
				var em = ctx.get("event_manager", null)
				if em != null:
					em.record_event(world, "life_stage_changed", [c.character_id], c.location_id, {"life_stage": c.life_stage, "age": c.age}, {"character_name": c.name, "life_stage": get_life_stage_label(c), "age": c.age})
			LifeIdentity.maybe_transition(world, c, ctx)
			if c.faction_id != "" and not c.system_suspended:
				FactionManager.try_promote(world, c, ctx)
		if c.is_at_end_of_lifespan(world_time):
			var cause: String = str(get_config().get("death", {}).get("old_age_cause", "寿元耗尽"))
			if kill_character(world, c, cause, ctx):
				deaths.append(c)
		else:
			var nd: int = _next_life_event_day(c, world_time, dpy)
			c._next_life_check_day = nd if nd > world_time else world_time + 1
	return deaths

static func ensure_character_life(world, character) -> void:
	if world == null or character == null:
		return
	var world_time: int = int(world.world_time)
	var dpy := days_per_year()
	# 旧存档/手工人物缺少出生日：按当前年龄推导，使当前世界日下年龄与 age 一致
	if character.birth_world_day == 0 and character.age > 0 and world_time == 0:
		character.birth_world_day = -character.age * dpy
	if character.lifespan <= 0:
		character.lifespan = maxi(1, base_lifespan_days(int(character.realm)))
	if character.life_stage == "":
		character.life_stage = stage_id_from_age(character.age)
	if not character.alive and character.death_day < 0:
		character.death_day = world_time

## 突破后延长寿元（境界基础寿元高于当前寿元时生效）。
static func on_realm_breakthrough(world, character, old_realm: int, new_realm: int) -> int:
	if character == null or not bool(get_config().get("lifespan_extended_on_breakthrough", true)):
		return 0
	var old_life: int = int(character.lifespan)
	if old_life <= 0:
		old_life = maxi(1, base_lifespan_days(old_realm))
	var new_life: int = maxi(old_life, base_lifespan_days(new_realm))
	character.lifespan = new_life
	var extension: int = new_life - old_life
	if extension > 0:
		var world_time: int = int(world.world_time) if world != null else 0
		character.personal_history.append({"world_day": world_time, "type": "lifespan_extended", "years": int(extension / days_per_year()), "text": "突破境界，寿元延长 %d 年" % int(extension / days_per_year())})
	return extension

## 杀死人物：停止一切行动、记录死亡事件、更新关系、势力继承、宿主系统失联。
static func kill_character(world, character, cause: String = "意外身亡", ctx: Dictionary = {}) -> bool:
	if world == null or character == null or not character.alive:
		return false
	var world_time: int = int(world.world_time)
	character.alive = false
	character.death_day = world_time
	character.death_cause = cause
	character.health = 0
	character.action_state = "dead"
	character.current_action = "dead"
	character.action_duration = 0
	character.personal_history.append({"world_day": world_time, "type": "death", "cause": cause, "age": character.age, "text": "卒于 %s，享年 %d 岁" % [cause, character.age]})

	# 势力：宗主/首领死亡 → 规则继任（先处理，便于写入死亡事件）
	var succession: Dictionary = FactionManager.handle_leader_death(world, character, ctx)

	# 宿主死亡：系统进入失联状态，保留绑定、档案与历史，暂不回收再投放
	var system_lost_contact := false
	var lost_system_id := ""
	if character.system_id != "":
		var sys_mgr = ctx.get("system_manager", null)
		var system: SystemInstance = null
		if sys_mgr != null and sys_mgr.has_method("get_system"):
			system = sys_mgr.get_system(character.system_id)
		if system != null:
			system.deployment_state = SystemInstance.DEPLOYMENT_LOST_CONTACT
			system_lost_contact = true
			lost_system_id = system.system_id
		character.personal_history.append({"world_day": world_time, "type": "system_lost_contact", "system_id": character.system_id, "text": "宿主身故，系统进入失联状态"})

	var event_type: String = str(get_config().get("death", {}).get("natural_death_event", "natural_death"))
	if cause != str(get_config().get("death", {}).get("old_age_cause", "寿元耗尽")):
		event_type = "character_death"
	var em = ctx.get("event_manager", null)
	var death_event_id := ""
	var state_changes: Dictionary = {"cause": cause, "age": character.age, "death_day": world_time}
	if not succession.is_empty():
		state_changes["succession"] = succession
	if system_lost_contact:
		state_changes["system_lost_contact"] = true
		state_changes["system_id"] = lost_system_id
	if em != null:
		var ev: Dictionary = em.record_event(world, event_type, [character.character_id], character.location_id, state_changes, {"character_name": character.name, "region_name": world.get_region_name(character.location_id), "cause": cause, "age": character.age})
		death_event_id = str(ev.get("event_id", ""))

	# 关系变化：亲近者哀悼（敬意变化/敌意衰减/共享事件），不删除既有历史
	var grief_cfg: Dictionary = get_config().get("death", {}).get("relationship_grief", {})
	var close_tags: Array = grief_cfg.get("close_tags", ["朋友", "师徒", "恩人"])
	var hostility_decay: float = float(grief_cfg.get("hostility_decay_ratio", 0.5))
	var close_respect_bonus: int = int(grief_cfg.get("close_respect_bonus", 5))
	for other in world.characters:
		if not (other is CharacterInstance) or other.character_id == character.character_id or not other.alive:
			continue
		var rec: Dictionary = RelationshipManager.get_record(world, other.character_id, character.character_id)
		if rec.is_empty():
			continue
		var close := false
		for tag in close_tags:
			if rec.get("relationship_tags", []).has(str(tag)):
				close = true
				break
		var deltas: Dictionary = {}
		if close:
			deltas["respect"] = close_respect_bonus
		if int(rec.get("hostility", 0)) > 0:
			var new_hostility: int = int(floor(float(rec.get("hostility", 0)) * (1.0 - hostility_decay)))
			deltas["hostility"] = new_hostility - int(rec.get("hostility", 0))
		if not deltas.is_empty():
			RelationshipManager.apply_directed_delta(world, other.character_id, character.character_id, deltas, death_event_id)
		other.personal_history.append({"world_day": world_time, "type": "acquaintance_death", "character_id": character.character_id, "name": character.name, "text": "%s 离世（%s）" % [character.name, cause]})

	# 弟子：记录师父离世，解除可拜师限制，保留师徒关系标签
	var apprentices_copy: Array = character.apprentices.duplicate()
	for aid in apprentices_copy:
		var apprentice: CharacterInstance = world.get_character(str(aid))
		if apprentice == null:
			continue
		apprentice.personal_history.append({"world_day": world_time, "type": "master_death", "master_id": character.character_id, "text": "师父 %s 离世" % character.name})
		if apprentice.master_id == character.character_id:
			apprentice.master_id = ""
		GoalManager.rebalance_after_event(world, apprentice, "master_death", world_time, ctx)

	if character.system_id != "":
		var qm = ctx.get("quest_manager", null)
		if qm != null and qm.has_method("on_host_death"):
			qm.on_host_death(world, character)
	return true
