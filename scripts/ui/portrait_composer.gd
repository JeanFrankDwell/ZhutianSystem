class_name PortraitComposer
extends RefCounted
## v8 像素级 1:1 锁定模块化立绘解析器与纹理缓存：
## - 读取 res://assets/portraits/portrait_parts.json
## - 严格四维隔离：gender × tier (hero/common) × age_stage (youth/adult/elder) × role / hair_profile
## - 严格规则：主角系（Hero/宿主/竞争宿主/候选宿主/宗主）零老年，普通 NPC 按年龄/长老身份匹配成青或长老池
## - 确定性哈希：同一人物在游戏全程、读档前后、各面板间保持 100% 一致的立绘外观

const MANIFEST_PATH := "res://assets/portraits/portrait_parts.json"
const PARTS_ROOT := "res://assets/portraits/parts"

static var _manifest: Dictionary = {}
static var _loaded: bool = false
static var _tex_cache: Dictionary = {}

static func ensure_loaded() -> bool:
	if _loaded:
		return not _manifest.is_empty()
	_loaded = true
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("PortraitComposer: manifest not found at %s" % MANIFEST_PATH)
		return false
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) == TYPE_DICTIONARY:
		_manifest = parsed
	return not _manifest.is_empty()

static func get_texture(rel_path: String) -> Texture2D:
	if rel_path == "":
		return null
	if _tex_cache.has(rel_path):
		return _tex_cache[rel_path] as Texture2D
	var full_path: String = "%s/%s" % [PARTS_ROOT, rel_path]
	var tex: Texture2D = null
	if ResourceLoader.exists(full_path):
		tex = load(full_path) as Texture2D
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(full_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	_tex_cache[rel_path] = tex
	return tex

static func _stable_hash(seed_text: String) -> int:
	# 确定性 FNV-1a 63-bit 哈希，避免不同运行时版本 hash() 差异
	var h: int = 2166136261
	var bytes: PackedByteArray = seed_text.to_utf8_buffer()
	for i in range(bytes.size()):
		h = ((h ^ int(bytes[i])) * 16777619) & 0x7FFFFFFF
	return h

static func resolve_character(character: CharacterInstance, world: WorldInstance = null) -> Dictionary:
	if character == null:
		return {}
	var is_candidate: bool = world != null and world.candidate_host_ids.has(character.character_id)
	var is_player_host: bool = character.system_id != "" and not character.is_competitor
	var is_rival_host: bool = character.is_competitor
	var is_leader: bool = character.social_status == "leader"
	var tier: String = "hero" if (is_player_host or is_rival_host or is_candidate or is_leader) else "common"
	var frame_id: String = "common_npc"
	if is_rival_host:
		frame_id = "rival_host"
	elif is_player_host or is_candidate:
		frame_id = "player_host"

	var gender := character.resolved_gender()

	var eff_age: String = "youth"
	if tier == "common":
		var stage: String = character.life_stage if character.life_stage != "" else CharacterInstance.compute_life_stage(character.age)
		var is_elder: bool = (stage == "elder" or character.age >= 55 or character.social_status == "elder")
		eff_age = "elder" if is_elder else "adult"

	var role: String = _resolve_role(tier, character)
	var seed_key: String = "%s|%s|%s" % [character.world_id, character.character_id, character.name]
	if world != null and world.world_flags.has("portrait_seed"):
		seed_key += "|" + str(int(world.world_flags.portrait_seed))
	return _resolve_parts(seed_key, gender, tier, eff_age, role, frame_id, character.alive)

# 旧战斗帧中法修为女性，其他三系为男性。补全另一套，场景与战斗共用。
# 纹理供 2D 绘制和 3D 着色器采样，按实际边界切出透明帧并缓存。
const VARIANT_ROWS := {
	"body": [0, 358, 0, 333, 680, 1086],
	"mage": [358, 724, 0, 310, 656, 1086],
	"poison": [724, 1085, 0, 325, 664, 1086],
	"sword": [1085, 1448, 0, 293, 620, 1086],
}
static var _fighter_frames := {}

static func fighter_texture(school: String, gender: String, frame: int) -> Texture2D:
	var original := "female" if school == "mage" else "male"
	if not VARIANT_ROWS.has(school) or gender == original:
		return PixelTheme.texture(school + str(frame) + ".png")
	var key := school + str(frame)
	if not _fighter_frames.has(key):
		var row: Array = VARIANT_ROWS[school]
		var col: int = [0, 2, 1][frame] if school == "body" else frame
		var rect := Rect2i(row[2 + col], row[0], row[3 + col] - row[2 + col], row[1] - row[0])
		var image := PixelTheme.texture("fighter_variants.png").get_image().get_region(rect)
		_fighter_frames[key] = ImageTexture.create_from_image(image.get_region(image.get_used_rect()))
	return _fighter_frames[key]

static func snapshot_gender(snap: Dictionary, world: WorldInstance = null) -> String:
	var cid := str(snap.get("character_id", ""))
	var actor := world.get_character(cid) if world != null and cid != "" else null
	if actor != null:
		return actor.resolved_gender()
	var explicit := CharacterInstance.normalize_gender(str(snap.get("gender", "")))
	if explicit in ["female", "male"]:
		return explicit
	var spec = snap.get("portrait_spec", {})
	if spec is Dictionary:
		if spec.get("gender") in ["female", "male"]:
			return spec.gender
		var base := str(spec.get("base_id", "")).left(3)
		if base in ["hf_", "cf_", "hm_", "cm_"]:
			return "female" if base in ["hf_", "cf_"] else "male"
	return CharacterInstance.infer_gender(str(snap.get("origin_character_id", cid)), str(snap.get("name", cid)), str(snap.get("origin_world_id", snap.get("world_id", ""))))

static func matches_gender(spec: Dictionary, gender: String) -> bool:
	if spec.is_empty() or spec.get("gender", gender) != gender or not ensure_loaded():
		return false
	for field in ["base_id", "wig_id", "acc_id"]:
		var part := str(spec.get(field, ""))
		if field == "acc_id" and part == "":
			continue
		var table: String = {"base_id":"bases", "wig_id":"wigs", "acc_id":"accessories"}[field]
		if not str(_manifest[table].get(part, {}).get("pool", "")).ends_with("_" + gender):
			return false
	return true

static func resolve_from_snapshot(snap_c: Dictionary, world: WorldInstance = null) -> Dictionary:
	var cid: String = str(snap_c.get("character_id", ""))
	if world != null and cid != "":
		var ch: CharacterInstance = world.get_character(cid)
		if ch != null:
			return resolve_character(ch, world)
	var nm: String = str(snap_c.get("name", cid))
	var gender := snapshot_gender(snap_c)
	var spec = snap_c.get("portrait_spec", {})
	if spec is Dictionary and matches_gender(spec, gender):
		return spec.duplicate(true)
	var sys_type: String = str(snap_c.get("system_type_id", ""))
	var team_id: int = int(snap_c.get("team_id", 0))
	var tier: String = "hero" if sys_type != "" or bool(snap_c.get("is_ascended", false)) else "common"
	var frame_id: String = "player_host" if (sys_type != "" and team_id == 0) else ("rival_host" if sys_type != "" else "common_npc")
	var role: String = str(snap_c.get("school", "sword"))
	var alive: bool = bool(snap_c.get("alive", true))
	return _resolve_parts("snap|" + cid + "|" + nm, gender, tier, "youth" if tier == "hero" else "adult", role, frame_id, alive)

static func _resolve_role(tier: String, character: CharacterInstance) -> String:
	if tier == "hero":
		if character.is_competitor:
			return "rival"
		if character.social_status == "leader":
			return "leader"
		var sch: String = character.combat_school
		if sch in ["sword", "body", "mage", "poison"]:
			return sch
		return "sword"
	match character.social_status:
		"merchant":
			return "merchant"
		"guard":
			return "guard"
		"outer_disciple", "inner_disciple":
			return "outer_disciple"
		"elder":
			return "elder"
		_:
			return "resident"

static func _resolve_parts(seed_key: String, gender: String, tier: String, eff_age: String, role: String, frame_id: String, alive: bool) -> Dictionary:
	if not ensure_loaded():
		return {}
	var pool: String = "%s_%s" % [tier, gender]
	var bases: Dictionary = _manifest.get("bases", {})
	var wigs: Dictionary = _manifest.get("wigs", {})
	var accs: Dictionary = _manifest.get("accessories", {})

	var cand_bases: Array[String] = []
	var role_bases: Array[String] = []
	for k in bases.keys():
		var b: Dictionary = bases[k]
		if str(b.get("pool", "")) == pool and str(b.get("age_stage", "")) == eff_age:
			cand_bases.append(str(k))
			if str(b.get("role", "")) == role:
				role_bases.append(str(k))
	cand_bases.sort()
	role_bases.sort()
	var base_pool: Array[String] = role_bases if not role_bases.is_empty() else cand_bases
	if base_pool.is_empty():
		return {}

	var h_base: int = _stable_hash(seed_key + "|base")
	var base_id: String = base_pool[h_base % base_pool.size()]

	var cand_wigs: Array[String] = []
	for k in wigs.keys():
		var w: Dictionary = wigs[k]
		if str(w.get("pool", "")) == pool and str(w.get("age_stage", "")) == eff_age:
			cand_wigs.append(str(k))
	cand_wigs.sort()
	if cand_wigs.is_empty():
		return {}

	var h_wig: int = _stable_hash(seed_key + "|wig")
	var wig_id: String = cand_wigs[h_wig % cand_wigs.size()]
	var hair_profile: String = str(wigs[wig_id].get("hair_profile", ""))

	var acc_id: String = ""
	var h_acc_roll: int = _stable_hash(seed_key + "|acc_roll") % 100
	var acc_chance: int = 80 if tier == "hero" else 48
	if h_acc_roll < acc_chance:
		var cand_accs: Array[String] = []
		var role_accs: Array[String] = []
		for k in accs.keys():
			var a: Dictionary = accs[k]
			if str(a.get("pool", "")) != pool:
				continue
			var compat: Array = a.get("compat_hair_profiles", [])
			if not (compat.has("any") or compat.has(hair_profile)):
				continue
			cand_accs.append(str(k))
			var a_roles: Array = a.get("roles", [])
			if a_roles.has(role):
				role_accs.append(str(k))
		cand_accs.sort()
		role_accs.sort()
		var acc_pool: Array[String] = role_accs if not role_accs.is_empty() else cand_accs
		if not acc_pool.is_empty():
			var h_acc: int = _stable_hash(seed_key + "|acc_pick")
			acc_id = acc_pool[h_acc % acc_pool.size()]

	return {
		"base_id": base_id,
		"wig_id": wig_id,
		"acc_id": acc_id,
		"frame_id": frame_id,
		"pool": pool,
		"eff_age": eff_age,
		"gender": gender,
		"tier": tier,
		"alive": alive,
	}
