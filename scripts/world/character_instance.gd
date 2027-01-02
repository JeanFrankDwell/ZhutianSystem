class_name CharacterInstance
extends RefCounted
## 人物实例：世界内重要 NPC / 候选宿主 / 已绑定宿主的运行时数据。
## MVP 0.5 扩展：年龄/寿命/人生阶段、六维性格、价值观、情绪、需求、长短目标、
## 关系记录（有方向）、社会身份/声望、已知人物、个人历史、决策历史、三层记忆字段。
## 旧存档（v1~v3）缺少的新字段在 from_dict / ensure_extended_defaults 中按原有属性与确定性种子生成。

const DEFAULT_DAYS_PER_YEAR := 360
const BIRTH_UNSET := -2147483648
const BASE_LIFESPAN_YEARS: Array[int] = [120, 180, 260, 420, 620, 880, 1200, 1600]
const DEFAULT_TRAITS := {
	"bravery": 0, "warmth": 0, "integrity": 0, "discipline": 0, "ambition": 0, "system_reliance": 0,
}
const PERSONALITY_TRAIT_BASE := {
	"勤勉": {"discipline": 35, "ambition": 15, "warmth": 5},
	"谨慎": {"bravery": -25, "discipline": 10, "integrity": 5},
	"友善": {"warmth": 35, "integrity": 10, "ambition": -5},
	"孤僻": {"warmth": -30, "bravery": -5, "discipline": 5},
	"好奇": {"ambition": 12, "bravery": 12, "discipline": -12, "warmth": 5},
	"坚韧": {"discipline": 20, "bravery": 12},
}

var character_id: String = ""
var world_id: String = ""
var name: String = ""
var gender: String = ""
var age: int = 18
# 性格（单一主特质，取自模板性格池；MVP 0.5 起同时存在六维性格 personality_traits）
var personality: String = ""
# 天赋：{"id","name","description","cultivation_multiplier"}
var talent: Dictionary = {}
# 境界下标（对应模板 realm_definitions）
var realm: int = 0
# 当前境界修炼进度
var cultivation_progress: int = 0
var health: int = 100
# 背包：resource_id -> 数量
var inventory: Dictionary = {}
var location_id: String = "":
	set(value):
		var old_loc: String = location_id
		location_id = value
		if _owner_world != null and old_loc != value:
			_owner_world._on_character_location_changed(self, old_loc, value)
var faction_id: String = "":
	set(value):
		var old_fid: String = faction_id
		faction_id = value
		if _owner_world != null and old_fid != value:
			_owner_world._on_character_faction_changed(self, old_fid, value)
# 运行时反向引用（不写入存档）：由 WorldInstance 在建立/重建索引时注入，供 location/faction 索引自动同步
var _owner_world = null
# 兼容字段：character_id -> 好感度（镜像自单向关系记录中的 affection）
var relationships: Dictionary = {}
var personal_goals: Array = []
# 已绑定系统实例 ID（空 = 未绑定）
var system_id: String = ""
var system_trust: int = 0
# 近期记忆（最多 30 条，结构 {world_time,event_type,text,event_id}）
var memories: Array = []
var alive: bool = true:
	set(value):
		var old_alive: bool = alive
		alive = value
		if _owner_world != null and old_alive != value:
			_owner_world._on_character_alive_changed(self, old_alive, value)
# 性能分析/分层模拟用运行时字段（不写入存档）
var _next_life_check_day: int = -1
var _last_sim_day: int = -1
var _sim_tier: String = ""
# 当前行动（idle / checkin / cultivate / rest / use_item / move / interact ...）
var action_state: String = "idle"

# ---- 签到与任务相关的运行时计数 ----
var checkin_total: int = 0
var checkin_streak: int = 0
var last_checkin_day: int = 0
var breakthrough_count: int = 0
## 系统吞噬最高境界修行者后获得的永久战力加成
var divine_help: Dictionary = {}
var absorbed_power: int = 0
# 曾到访过的区域 ID 列表
var visited_regions: Array = []

# ---- MVP 0.5 扩展字段 ----
# 出生世界日（可为负：世界日 0 时已 age 岁）
var birth_world_day: int = 0
# 迁移标记：旧存档缺少 birth_world_day 时，读取后按世界时间重新对齐年龄（不写入存档）
var birth_was_unset: bool = false
# 寿命（世界日，0 表示未初始化，按境界基础寿命推导）
var lifespan: int = 0
# 人生阶段：child / youth / adult / middle / elder
var life_stage: String = ""
# 六维性格：bravery / warmth / integrity / discipline / ambition / system_reliance，范围 -100..100
var personality_traits: Dictionary = {}
var values: Dictionary = {}
# 情绪：{"mood": -100..100, "stress": 0..100}
var emotional_state: Dictionary = {}
# 需求：cultivation/safety/belonging/esteem/rest，0..100（越高越需要）
var needs: Dictionary = {}
var short_term_goals: Array = []
var long_term_goals: Array = []
# 当前行动（与 action_state 同步）
var current_action: String = "idle"
# 当前行动剩余持续天数
var action_duration: int = 0
# 行动冷却：action_id -> 可再次执行的起始世界日
var action_cooldowns: Dictionary = {}
var social_status: String = "resident"
var reputation: int = 0
# 人生职业身份（可与宗门/势力职阶同时存在，并随人生阶段变化）
var profession_id: String = ""
var profession_name: String = ""
var profession_description: String = ""
var identity_history: Array = []
var last_identity_change_day: int = -1
var known_characters: Array = []
var relationship_ids: Array = []
var personal_history: Array = []
var memory_ids: Array = []
var decision_history: Array = []
# 重要长期记忆（第三层记忆见 MemoryManager：近期 memories / important_memories / life_summary）
var important_memories: Array = []
var life_summary: String = ""
var life_summary_day: int = -1
var death_day: int = -1
var death_cause: String = ""
var system_bind_day: int = 0
# 有方向关系记录：target_id -> {source_character_id,target_character_id,familiarity,affection,trust,respect,hostility,relationship_tags,shared_event_ids,last_interaction_day}
var relations: Dictionary = {}
var faction_task_count: int = 0
var faction_contribution: int = 0
var master_id: String = ""
var apprentices: Array = []
# 玩家建议：{"advice": String, "day": int, "expires_day": int}
var pending_advice: Dictionary = {}
# 行动计数器：action_id -> 成功执行次数；以及 "help:<target_id>" 定向帮助计数（玩家任务进度用）
var action_counters: Dictionary = {}

# ---- MVP 0.6：竞争宿主 / 战斗流派 / 装备 / 系统词条次数 ----
const COMBAT_SCHOOLS: Array[String] = ["sword", "body", "mage", "poison"]
const SCHOOL_SKILLS := {
	"sword": ["qingfeng_qi", "liuguang_3", "taying_step", "wanjian_chaos"],
	"body": ["suiyan_fist", "handi_strike", "benlei_dash", "jinshen_zhenyue"],
	"mage": ["linghuo_bolt", "bingfeng_array", "huayan_art", "jiuxiao_lei_yu"],
	"poison": ["duzhen", "shigu_mist", "sheying_dun", "wandu_shixin"],
}
const SCHOOL_NAMES := {"sword": "剑修", "body": "体修", "mage": "法修", "poison": "毒修"}
const SCHOOL_EQUIPMENT := {
	"sword": {"weapon": "青锋剑", "armor": "轻云袍"},
	"body": {"weapon": "铁骨拳套", "armor": "玄岩甲"},
	"mage": {"weapon": "灵木法杖", "armor": "星纹法袍"},
	"poison": {"weapon": "淬毒短刃", "armor": "幽影衣"},
}
var combat_school: String = ""
var combat_skills: Array = []
var equipment: Dictionary = {}
# 战斗词条剩余次数（如护命）：affix_id -> 剩余次数；永久保存，读档/回放/重进不恢复
var combat_affix_charges: Dictionary = {}
# 竞争宿主相关字段（普通人物为空/false）
var is_competitor: bool = false
var supplier_id: String = ""
var known_systems: Array = []
var competitor_growth_history: Array = []
var competitor_quests: Array = []
# 运行时战斗锁定（不写入人物存档；由 CombatManager 根据进行中的战斗恢复）
var in_battle: bool = false
var in_battle_id: String = ""

# ---- MVP 0.7：天魔污染 / 飞升资格 / 宿主堕魔 ----
# 人物污染与世界污染独立计算；保留原始身份、记忆、关系与经历，不删除人物。
var corruption_value: float = 0.0
var corruption_stage: int = 0
var corruption_source_id: String = ""
var corruption_resistance: float = 0.0
var consciousness: float = 100.0
var corrupted_traits: Dictionary = {}
var corrupted_skills: Array = []
var original_alignment: String = ""
var purification_state: String = "none"   # none / resisting / purified / sealed / suppressed / fallen
var corruption_history: Array = []
# 飞升资格记录（0.7 仅记录，不执行飞升）
var ascension_eligible: bool = false
var ascension_rank: String = ""
# 宿主完全堕魔：进入失控状态、暂停普通系统任务收益、保留身份与绑定历史
var demon_fallen: bool = false
var system_suspended: bool = false
var host_corruption_refused_advice: bool = false
# ---- MVP 0.8：飞升后原世界人物保留用于关系/历史查询，但不再执行原世界行动 ----
var ascended: bool = false
var ascended_id: String = ""
var ascension_tick: int = -1

func to_dict() -> Dictionary:
	return {
		"character_id": character_id,
		"world_id": world_id,
		"name": name,
		"gender": resolved_gender(),
		"age": age,
		"personality": personality,
		"talent": talent.duplicate(true),
		"realm": realm,
		"cultivation_progress": cultivation_progress,
		"health": health,
		"inventory": inventory.duplicate(true),
		"location_id": location_id,
		"faction_id": faction_id,
		"relationships": relationships.duplicate(true),
		"personal_goals": personal_goals.duplicate(),
		"system_id": system_id,
		"system_trust": system_trust,
		"memories": memories.duplicate(true),
		"alive": alive,
		"action_state": action_state,
		"checkin_total": checkin_total,
		"checkin_streak": checkin_streak,
		"last_checkin_day": last_checkin_day,
		"breakthrough_count": breakthrough_count,
		"divine_help": divine_help.duplicate(true),
		"absorbed_power": absorbed_power,
		"visited_regions": visited_regions.duplicate(),
		# ---- 0.5 ----
		"birth_world_day": birth_world_day,
		"lifespan": lifespan,
		"life_stage": life_stage,
		"personality_traits": personality_traits.duplicate(true),
		"values": values.duplicate(true),
		"emotional_state": emotional_state.duplicate(true),
		"needs": needs.duplicate(true),
		"short_term_goals": short_term_goals.duplicate(true),
		"long_term_goals": long_term_goals.duplicate(true),
		"current_action": current_action,
		"action_duration": action_duration,
		"action_cooldowns": action_cooldowns.duplicate(true),
		"social_status": social_status,
		"reputation": reputation,
		"profession_id": profession_id,
		"profession_name": profession_name,
		"profession_description": profession_description,
		"identity_history": identity_history.duplicate(true),
		"last_identity_change_day": last_identity_change_day,
		"known_characters": known_characters.duplicate(),
		"relationship_ids": relationship_ids.duplicate(),
		"personal_history": personal_history.duplicate(true),
		"memory_ids": memory_ids.duplicate(),
		"decision_history": decision_history.duplicate(true),
		"important_memories": important_memories.duplicate(true),
		"life_summary": life_summary,
		"life_summary_day": life_summary_day,
		"death_day": death_day,
		"death_cause": death_cause,
		"system_bind_day": system_bind_day,
		"relations": relations.duplicate(true),
		"faction_task_count": faction_task_count,
		"faction_contribution": faction_contribution,
		"master_id": master_id,
		"apprentices": apprentices.duplicate(),
		"pending_advice": pending_advice.duplicate(true),
		"action_counters": action_counters.duplicate(true),
		# ---- 0.6 ----
		"combat_school": combat_school,
		"combat_skills": combat_skills.duplicate(),
		"equipment": equipment.duplicate(true),
		"combat_affix_charges": combat_affix_charges.duplicate(true),
		"is_competitor": is_competitor,
		"supplier_id": supplier_id,
		"known_systems": known_systems.duplicate(true),
		"competitor_growth_history": competitor_growth_history.duplicate(true),
		"competitor_quests": competitor_quests.duplicate(true),
		# ---- 0.7 ----
		"corruption_value": corruption_value,
		"corruption_stage": corruption_stage,
		"corruption_source_id": corruption_source_id,
		"corruption_resistance": corruption_resistance,
		"consciousness": consciousness,
		"corrupted_traits": corrupted_traits.duplicate(true),
		"corrupted_skills": corrupted_skills.duplicate(),
		"original_alignment": original_alignment,
		"purification_state": purification_state,
		"corruption_history": corruption_history.duplicate(true),
		"ascension_eligible": ascension_eligible,
		"ascension_rank": ascension_rank,
		"demon_fallen": demon_fallen,
		"system_suspended": system_suspended,
		"host_corruption_refused_advice": host_corruption_refused_advice,
		"ascended": ascended,
		"ascended_id": ascended_id,
		"ascension_tick": ascension_tick,
	}

static func from_dict(data: Dictionary) -> CharacterInstance:
	var c := CharacterInstance.new()
	c.character_id = str(data.get("character_id", ""))
	c.world_id = str(data.get("world_id", ""))
	c.name = str(data.get("name", ""))
	c.gender = normalize_gender(str(data.get("gender", "")))
	c.age = int(data.get("age", 18))
	c.personality = str(data.get("personality", ""))
	var raw_talent = data.get("talent", {})
	c.talent = raw_talent.duplicate(true) if typeof(raw_talent) == TYPE_DICTIONARY else {}
	c.realm = int(data.get("realm", 0))
	c.cultivation_progress = int(data.get("cultivation_progress", 0))
	c.health = int(data.get("health", 100))
	var raw_inventory = data.get("inventory", {})
	if typeof(raw_inventory) == TYPE_DICTIONARY:
		for key in raw_inventory:
			c.inventory[str(key)] = int(raw_inventory[key])
	c.location_id = str(data.get("location_id", ""))
	c.faction_id = str(data.get("faction_id", ""))
	var raw_rel = data.get("relationships", {})
	if typeof(raw_rel) == TYPE_DICTIONARY:
		for key in raw_rel:
			c.relationships[str(key)] = int(raw_rel[key])
	var raw_goals = data.get("personal_goals", [])
	if typeof(raw_goals) == TYPE_ARRAY:
		c.personal_goals = raw_goals.duplicate()
	elif typeof(raw_goals) == TYPE_STRING and str(raw_goals) != "":
		c.personal_goals = [str(raw_goals)]
	c.system_id = str(data.get("system_id", ""))
	c.system_trust = int(data.get("system_trust", 0))
	var raw_mem = data.get("memories", [])
	if typeof(raw_mem) == TYPE_ARRAY:
		c.memories = raw_mem.duplicate(true)
	c.alive = bool(data.get("alive", true))
	c.action_state = str(data.get("action_state", "idle"))
	c.checkin_total = int(data.get("checkin_total", 0))
	c.checkin_streak = int(data.get("checkin_streak", 0))
	c.last_checkin_day = int(data.get("last_checkin_day", 0))
	c.breakthrough_count = int(data.get("breakthrough_count", 0))
	c.divine_help = _dict_copy(data.get("divine_help", {}))
	c.absorbed_power = int(data.get("absorbed_power", 0))
	var raw_visited = data.get("visited_regions", [])
	if typeof(raw_visited) == TYPE_ARRAY:
		c.visited_regions = raw_visited.duplicate()

	# ---- 0.5 扩展字段（缺失时使用兼容默认值，随后由 ensure_extended_defaults 补全）----
	c.birth_was_unset = not data.has("birth_world_day")
	c.birth_world_day = int(data.get("birth_world_day", BIRTH_UNSET))
	c.lifespan = int(data.get("lifespan", 0))
	c.life_stage = str(data.get("life_stage", ""))
	c.personality_traits = _dict_copy(data.get("personality_traits", {}))
	c.values = _dict_copy(data.get("values", {}))
	c.emotional_state = _dict_copy(data.get("emotional_state", {}))
	c.needs = _dict_copy(data.get("needs", {}))
	var raw_stg = data.get("short_term_goals", [])
	if typeof(raw_stg) == TYPE_ARRAY:
		c.short_term_goals = raw_stg.duplicate(true)
	var raw_ltg = data.get("long_term_goals", [])
	if typeof(raw_ltg) == TYPE_ARRAY:
		c.long_term_goals = raw_ltg.duplicate(true)
	c.current_action = str(data.get("current_action", c.action_state))
	c.action_duration = int(data.get("action_duration", 0))
	c.action_cooldowns = _dict_copy(data.get("action_cooldowns", {}))
	c.social_status = str(data.get("social_status", ""))
	c.reputation = int(data.get("reputation", 0))
	c.profession_id = str(data.get("profession_id", ""))
	c.profession_name = str(data.get("profession_name", ""))
	c.profession_description = str(data.get("profession_description", ""))
	var raw_identity_history = data.get("identity_history", [])
	if typeof(raw_identity_history) == TYPE_ARRAY:
		c.identity_history = raw_identity_history.duplicate(true)
	c.last_identity_change_day = int(data.get("last_identity_change_day", -1))
	var raw_known = data.get("known_characters", [])
	if typeof(raw_known) == TYPE_ARRAY:
		c.known_characters = raw_known.duplicate()
	var raw_rids = data.get("relationship_ids", [])
	if typeof(raw_rids) == TYPE_ARRAY:
		c.relationship_ids = raw_rids.duplicate()
	var raw_hist = data.get("personal_history", [])
	if typeof(raw_hist) == TYPE_ARRAY:
		c.personal_history = raw_hist.duplicate(true)
	var raw_mids = data.get("memory_ids", [])
	if typeof(raw_mids) == TYPE_ARRAY:
		c.memory_ids = raw_mids.duplicate()
	var raw_dec = data.get("decision_history", [])
	if typeof(raw_dec) == TYPE_ARRAY:
		c.decision_history = raw_dec.duplicate(true)
	var raw_imp = data.get("important_memories", [])
	if typeof(raw_imp) == TYPE_ARRAY:
		c.important_memories = raw_imp.duplicate(true)
	c.life_summary = str(data.get("life_summary", ""))
	c.life_summary_day = int(data.get("life_summary_day", -1))
	c.death_day = int(data.get("death_day", -1))
	c.death_cause = str(data.get("death_cause", ""))
	c.system_bind_day = int(data.get("system_bind_day", 0))
	var raw_relations = data.get("relations", {})
	if typeof(raw_relations) == TYPE_DICTIONARY:
		c.relations = raw_relations.duplicate(true)
	c.faction_task_count = int(data.get("faction_task_count", 0))
	c.faction_contribution = int(data.get("faction_contribution", 0))
	c.master_id = str(data.get("master_id", ""))
	var raw_app = data.get("apprentices", [])
	if typeof(raw_app) == TYPE_ARRAY:
		c.apprentices = raw_app.duplicate()
	c.pending_advice = _dict_copy(data.get("pending_advice", {}))
	c.action_counters = _dict_copy(data.get("action_counters", {}))
	# ---- 0.6 ----
	c.combat_school = str(data.get("combat_school", ""))
	var raw_cskills = data.get("combat_skills", [])
	if typeof(raw_cskills) == TYPE_ARRAY:
		c.combat_skills = raw_cskills.duplicate()
	c.equipment = _dict_copy(data.get("equipment", {}))
	c.combat_affix_charges = _dict_copy(data.get("combat_affix_charges", {}))
	c.is_competitor = bool(data.get("is_competitor", false))
	c.supplier_id = str(data.get("supplier_id", ""))
	var raw_known_sys = data.get("known_systems", [])
	if typeof(raw_known_sys) == TYPE_ARRAY:
		c.known_systems = raw_known_sys.duplicate(true)
	var raw_growth = data.get("competitor_growth_history", [])
	if typeof(raw_growth) == TYPE_ARRAY:
		c.competitor_growth_history = raw_growth.duplicate(true)
	var raw_cquests = data.get("competitor_quests", [])
	if typeof(raw_cquests) == TYPE_ARRAY:
		c.competitor_quests = raw_cquests.duplicate(true)
	# ---- 0.7 ----
	c.corruption_value = clampf(float(data.get("corruption_value", 0.0)), 0.0, 100.0)
	c.corruption_stage = clampi(int(data.get("corruption_stage", 0)), 0, 5)
	c.corruption_source_id = str(data.get("corruption_source_id", ""))
	c.corruption_resistance = clampf(float(data.get("corruption_resistance", 0.0)), 0.0, 100.0)
	c.consciousness = clampf(float(data.get("consciousness", 100.0)), 0.0, 100.0)
	c.corrupted_traits = _dict_copy(data.get("corrupted_traits", {}))
	var raw_corr_skills = data.get("corrupted_skills", [])
	if typeof(raw_corr_skills) == TYPE_ARRAY:
		c.corrupted_skills = raw_corr_skills.duplicate()
	c.original_alignment = str(data.get("original_alignment", ""))
	c.purification_state = str(data.get("purification_state", "none"))
	var raw_chist = data.get("corruption_history", [])
	if typeof(raw_chist) == TYPE_ARRAY:
		c.corruption_history = raw_chist.duplicate(true)
	c.ascension_eligible = bool(data.get("ascension_eligible", false))
	c.ascension_rank = str(data.get("ascension_rank", ""))
	c.demon_fallen = bool(data.get("demon_fallen", false))
	c.system_suspended = bool(data.get("system_suspended", false))
	c.host_corruption_refused_advice = bool(data.get("host_corruption_refused_advice", false))
	c.ascended = bool(data.get("ascended", false))
	c.ascended_id = str(data.get("ascended_id", ""))
	c.ascension_tick = int(data.get("ascension_tick", -1))
	c.ensure_extended_defaults(0)
	# 兼容字段 relationships 由单向关系记录派生，不重复写入存档
	if c.relationships.is_empty() and not c.relations.is_empty():
		for tid in c.relations:
			var rec = c.relations[tid]
			if typeof(rec) == TYPE_DICTIONARY:
				c.relationships[str(tid)] = int(rec.get("affection", 0))
	return c

static func _dict_copy(value) -> Dictionary:
	return value.duplicate(true) if typeof(value) == TYPE_DICTIONARY else {}

## 为缺失的 0.5 字段补全默认值（由原有属性与确定性种子生成，不随机、不影响既有数值）。
func ensure_extended_defaults(world_time: int) -> void:
	if birth_was_unset:
		birth_world_day = maxi(0, world_time) - age * DEFAULT_DAYS_PER_YEAR
	elif birth_world_day == BIRTH_UNSET or (birth_world_day == 0 and age > 0):
		birth_world_day = maxi(0, world_time) - age * DEFAULT_DAYS_PER_YEAR
	if gender != "male" and gender != "female":
		gender = resolved_gender()
	if lifespan <= 0:
		lifespan = base_lifespan_for_realm(realm)
	if life_stage == "":
		life_stage = compute_life_stage(age)
	if personality_traits.is_empty():
		personality_traits = generate_traits(personality, hash(character_id + "|" + name + "|" + world_id))
	if values.is_empty():
		values = derive_values(personality_traits)
	if emotional_state.is_empty():
		emotional_state = {"mood": 0, "stress": 15}
	else:
		if not emotional_state.has("mood"):
			emotional_state["mood"] = 0
		if not emotional_state.has("stress"):
			emotional_state["stress"] = 15
	if needs.is_empty():
		needs = default_needs()
	else:
		var defaults: Dictionary = default_needs()
		for k in defaults:
			if not needs.has(k):
				needs[k] = defaults[k]
	if current_action == "":
		current_action = action_state
	if social_status == "":
		social_status = default_social_status(faction_id, realm)
	LifeIdentity.ensure_initial(self)
	if relationship_ids.is_empty() and not relations.is_empty():
		relationship_ids = relations.keys()
	# 旧存档仅有人物 relationships（好感度）时，转换为单向关系记录
	if relations.is_empty() and not relationships.is_empty():
		for tid in relationships:
			var aff: int = int(relationships[tid])
			relations[str(tid)] = RelationshipManager.make_record(character_id, str(tid), mini(30, absi(aff)), aff, maxi(0, aff), maxi(0, aff / 2), maxi(0, -aff), [], [], 0)
		relationship_ids = relations.keys()
	if known_characters.is_empty():
		for tid in relations:
			if not known_characters.has(str(tid)):
				known_characters.append(str(tid))
	# ---- MVP 0.6 默认战斗流派/技能/装备（确定性，不消耗 rng）----
	if combat_school == "" or not COMBAT_SCHOOLS.has(combat_school):
		combat_school = COMBAT_SCHOOLS[absi(hash(character_id + "|" + world_id + "|school")) % COMBAT_SCHOOLS.size()]
	var skill_seed: int = int(hash(character_id + "|" + world_id + "|skills")) & 0x7FFFFFFF
	var desired_skill_count: int = SkillDefinition.desired_skill_count_for_realm(realm)
	if combat_skills.is_empty() or combat_skills.size() < desired_skill_count:
		combat_skills = SkillDefinition.build_character_skills(combat_school, realm, skill_seed, combat_skills)
	if equipment.is_empty():
		var eq_names: Dictionary = SCHOOL_EQUIPMENT.get(combat_school, SCHOOL_EQUIPMENT["sword"])
		equipment = {
			"weapon": {"id": combat_school + "_weapon", "name": str(eq_names.get("weapon", "凡铁兵刃")), "attack_bonus": 4 + int(realm) * 2, "crit_bonus": 0.02},
			"armor": {"id": combat_school + "_armor", "name": str(eq_names.get("armor", "粗布衣")), "defense_bonus": 3 + int(realm), "hp_bonus": 10 + int(realm) * 5},
		}
	if short_term_goals.is_empty() and long_term_goals.is_empty():
		GoalManager.initialize_goals(self, world_time)
	# MVP 0.7：污染/飞升默认字段（不覆盖已有值）
	if original_alignment == "":
		original_alignment = faction_id if faction_id != "" else "散修"
	if purification_state == "":
		purification_state = "none"

func get_school_name() -> String:
	return str(SCHOOL_NAMES.get(combat_school, combat_school))

static func normalize_gender(value: String) -> String:
	match value.strip_edges().to_lower():
		"female", "女", "女性", "f": return "female"
		"male", "男", "男性", "m": return "male"
	return ""

func resolved_gender() -> String:
	var value := normalize_gender(gender)
	return value if value != "" else infer_gender(character_id, name, world_id)

func gender_label() -> String:
	return "女" if resolved_gender() == "female" else "男"

static func infer_gender(cid: String, display_name: String, wid: String = "") -> String:
	const FEMALE_HINTS := ["若雪", "灵儿", "晚晴", "寒烟", "疏影", "听雨", "惊鸿", "清羽", "九歌", "雪", "儿", "晴", "烟", "影", "璃", "瑶", "婉", "嫣", "霜", "莲", "蓉", "兰", "月"]
	const MALE_HINTS := ["明远", "子墨", "长风", "逸尘", "知行", "问天", "怀瑾", "青云", "星河", "松", "砚", "锋", "烈", "毅", "霄", "阳", "炎", "轩", "辰"]
	for h in FEMALE_HINTS:
		if display_name.find(h) >= 0:
			return "female"
	for h in MALE_HINTS:
		if display_name.find(h) >= 0:
			return "male"
	return "male" if (absi(hash(cid + "|" + display_name + "|" + wid + "|gender")) % 2) == 0 else "female"

func get_combat_affix_charge(affix_id: String) -> int:
	return int(combat_affix_charges.get(affix_id, 0))

func add_combat_affix_charges(affix_id: String, amount: int) -> void:
	if affix_id == "":
		return
	combat_affix_charges[affix_id] = maxi(0, get_combat_affix_charge(affix_id) + amount)

static func base_lifespan_for_realm(realm_index: int) -> int:
	var years: int = BASE_LIFESPAN_YEARS[clampi(realm_index, 0, BASE_LIFESPAN_YEARS.size() - 1)]
	return years * DEFAULT_DAYS_PER_YEAR

static func compute_life_stage(age_years: int) -> String:
	if age_years <= 15:
		return "child"
	if age_years <= 29:
		return "youth"
	if age_years <= 49:
		return "adult"
	if age_years <= 64:
		return "middle"
	return "elder"

static func generate_traits(personality_name: String, seed_value: int) -> Dictionary:
	var result: Dictionary = DEFAULT_TRAITS.duplicate(true)
	var base = PERSONALITY_TRAIT_BASE.get(personality_name, {})
	if typeof(base) == TYPE_DICTIONARY:
		for k in base:
			result[k] = int(result.get(k, 0)) + int(base[k])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value & 0x7FFFFFFF
	if rng.seed == 0:
		rng.seed = 1
	for k in result.keys():
		result[k] = clampi(int(result[k]) + rng.randi_range(-10, 10), -100, 100)
	return result

static func derive_values(traits: Dictionary) -> Dictionary:
	return {
		"family": clampi(int(traits.get("warmth", 0)), -100, 100),
		"freedom": clampi(int(traits.get("bravery", 0)), -100, 100),
		"order": clampi(int(traits.get("integrity", 0)), -100, 100),
		"knowledge": clampi(int(traits.get("discipline", 0)), -100, 100),
		"power": clampi(int(traits.get("ambition", 0)), -100, 100),
	}

static func default_needs() -> Dictionary:
	return {"cultivation": 65, "safety": 70, "belonging": 55, "esteem": 45, "rest": 80}

static func default_social_status(faction: String, realm_index: int) -> String:
	if faction == "qingyun_sect":
		if realm_index >= 2:
			return "elder"
		if realm_index == 1:
			return "inner_disciple"
		return "outer_disciple"
	if faction == "town_guard":
		return "guard"
	if faction == "spirit_guild":
		return "merchant"
	return "resident"

## 背包中某资源数量。
func get_item_count(resource_id: String) -> int:
	return int(inventory.get(resource_id, 0))

func add_item(resource_id: String, amount: int) -> void:
	inventory[resource_id] = maxi(0, get_item_count(resource_id) + amount)

## 记录近期记忆（最多 max_entries 条，默认 30；重要记忆由 MemoryManager 单独长期保存）。
func add_memory(world_time: int, event_type: String, text: String, max_entries: int = 30, event_id: String = "") -> void:
	memories.append({"world_time": world_time, "event_type": event_type, "text": text, "event_id": event_id})
	while memories.size() > max_entries:
		memories.pop_front()
	mark_memory_id(event_id)

# 运行时去重集合（不写入存档）：避免 memory_ids 长期增长后每次事件 O(n) 线性查找
var _memory_id_set: Dictionary = {}

func has_memory_id(event_id: String) -> bool:
	if event_id == "":
		return false
	if _memory_id_set.is_empty() and not memory_ids.is_empty():
		for mid in memory_ids:
			_memory_id_set[str(mid)] = true
	return _memory_id_set.has(event_id)

func mark_memory_id(event_id: String) -> void:
	if event_id == "":
		return
	if _memory_id_set.is_empty() and not memory_ids.is_empty():
		for mid in memory_ids:
			_memory_id_set[str(mid)] = true
	if not _memory_id_set.has(event_id):
		_memory_id_set[event_id] = true
		memory_ids.append(event_id)

func sync_action(action_id: String, duration_days: int = 1) -> void:
	action_state = action_id
	current_action = action_id
	action_duration = maxi(0, duration_days)

## 当前世界日下的人物年龄（按 360 日/年）。
func get_age_days(world_time: int, days_per_year: int = DEFAULT_DAYS_PER_YEAR) -> int:
	return maxi(0, world_time - birth_world_day)

func get_age_years(world_time: int, days_per_year: int = DEFAULT_DAYS_PER_YEAR) -> int:
	return int(floor(float(get_age_days(world_time, days_per_year)) / float(maxi(1, days_per_year))))

func is_at_end_of_lifespan(world_time: int) -> bool:
	return get_age_days(world_time) >= lifespan

func status_name() -> String:
	return str({"resident":"居民","guard":"守卫","merchant":"商人","leader":"掌门","elder":"长老","inner_disciple":"内门弟子","outer_disciple":"外门弟子","disciple":"弟子","rogue":"散修","core_disciple":"真传弟子"}.get(social_status,"修士"))

func identity_name() -> String:
	if profession_name != "":
		return profession_name
	return status_name()

func identity_line() -> String:
	var role: String = status_name()
	if profession_name == "" or profession_name == role:
		return role
	return "%s · %s" % [profession_name, role]
