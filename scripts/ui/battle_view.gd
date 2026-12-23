class_name BattleView
extends Control
## 原创 2D 竞技场绘制：只读展示 CombatSimulation 的真实状态（位置/投射物/区域/状态/伤害），
## 不修改任何战斗数值，也不接受玩家对战斗的操作指令。

var snapshot: Dictionary = {}
var camera: BattleCamera = null
var view_mode: String = "live"   # live / replay / result
var host_id: String = ""
var _bg_phase: float = 0.0
var _current_xf: Transform2D = Transform2D.IDENTITY

const TEAM_COLORS := [Color(0.30, 0.66, 1.0), Color(1.0, 0.36, 0.36)]
const TEAM_COLORS_DARK := [Color(0.10, 0.28, 0.52), Color(0.52, 0.12, 0.14)]
const SCHOOL_COLORS := {
	"sword": Color(0.78, 0.92, 1.0),
	"body": Color(0.96, 0.72, 0.36),
	"mage": Color(0.78, 0.58, 1.0),
	"poison": Color(0.50, 0.92, 0.46),
}

func setup(cam: BattleCamera) -> void:
	camera = cam
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_process(true)

func set_snapshot(snap: Dictionary, mode: String = "live") -> void:
	snapshot = snap
	view_mode = mode
	queue_redraw()

func _process(delta: float) -> void:
	if visible and not snapshot.is_empty():
		_bg_phase += delta
		queue_redraw()

func _to_vec2(v) -> Vector2:
	if typeof(v) == TYPE_DICTIONARY:
		return Vector2(float(v.get("x", 0.0)), float(v.get("y", 0.0)))
	if v is Vector2:
		return v
	return Vector2.ZERO

func _draw() -> void:
	var rect: Rect2 = Rect2(Vector2.ZERO, size)
	# 背景：深色石质竞技场
	draw_rect(rect, Color(0.035, 0.045, 0.075, 1.0))
	if snapshot.is_empty():
		var f0: Font = ThemeDB.fallback_font
		draw_string(f0, size * 0.5 + Vector2(-90, 0), "等待战斗数据...", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.7, 0.76, 0.85))
		return
	if camera == null:
		return
	var arena: Dictionary = snapshot.get("arena", {}) if typeof(snapshot.get("arena", {})) == TYPE_DICTIONARY else {}
	var arena_size: Vector2 = Vector2(float(arena.get("width", 960.0)), float(arena.get("height", 540.0)))
	var origin_t: Dictionary = camera.get_transform_for(size)
	var scale_f: float = float(origin_t["scale"])
	var origin: Vector2 = origin_t["origin"]
	var xf := Transform2D(0.0, Vector2(scale_f, scale_f), 0.0, origin)
	_current_xf = xf
	# 竞技场底板
	var arena_rect: Rect2 = Rect2(Vector2.ZERO, arena_size)
	draw_set_transform_matrix(xf)
	draw_rect(Rect2(-40, -40, arena_size.x + 80, arena_size.y + 80), Color(0.02, 0.025, 0.045, 1.0))
	draw_rect(arena_rect, Color(0.075, 0.095, 0.14, 1.0))
	# 地板纹理与网格
	var grid_color := Color(0.16, 0.20, 0.28, 0.55)
	for gx in range(0, int(arena_size.x) + 1, 60):
		draw_line(Vector2(gx, 0), Vector2(gx, arena_size.y), grid_color, 1.0 / maxf(0.4, scale_f))
	for gy in range(0, int(arena_size.y) + 1, 60):
		draw_line(Vector2(0, gy), Vector2(arena_size.x, gy), grid_color, 1.0 / maxf(0.4, scale_f))
	# 中央阵纹
	draw_arc(arena_size * 0.5, 96.0, 0.0, TAU, 48, Color(0.24, 0.30, 0.42, 0.5), 2.0)
	draw_arc(arena_size * 0.5, 170.0, 0.0, TAU, 64, Color(0.20, 0.25, 0.36, 0.32), 1.5)
	draw_arc(arena_size * 0.5, 32.0, 0.0, TAU, 24, Color(0.30, 0.38, 0.52, 0.5), 1.5)
	for i in range(4):
		var ang: float = float(i) * PI * 0.5 + _bg_phase * 0.12
		var p: Vector2 = arena_size * 0.5 + Vector2(cos(ang), sin(ang)) * 132.0
		draw_circle(p, 5.0, Color(0.36, 0.46, 0.62, 0.55))
	# 边框
	draw_rect(arena_rect, Color(0.44, 0.58, 0.78, 0.85), false, 2.0 / maxf(0.4, scale_f))
	# 区域效果
	for raw_z in snapshot.get("zones", []):
		if typeof(raw_z) != TYPE_DICTIONARY:
			continue
		var z: Dictionary = raw_z
		var zp: Vector2 = _to_vec2(z.get("position", {}))
		var zr: float = float(z.get("radius", 120.0))
		var team_z: int = int(z.get("team_id", 0))
		var zcol: Color = TEAM_COLORS[clampi(team_z, 0, 1)]
		var warn: float = float(z.get("warning_remaining", 0.0))
		var zvis: Dictionary = z.get("visual_ref", {}) if typeof(z.get("visual_ref", {})) == TYPE_DICTIONARY else {}
		var zdanger: bool = bool(zvis.get("danger_warning", false)) or str(zvis.get("shape", "")) == "corruption_domain" or str(z.get("skill_id", "")) == "demon_domain"
		if zdanger:
			# 天魔污染领域：紫黑魔气 + 危险预警（预警阶段闪烁警示圈）
			var pulse: float = 0.5 + 0.5 * sin(_bg_phase * 8.0)
			var purple: Color = Color(0.48, 0.16, 0.72)
			if warn > 0.0:
				draw_circle(zp, zr, Color(0.10, 0.02, 0.16, 0.42 + 0.10 * pulse))
				draw_arc(zp, zr, 0.0, TAU, 56, Color(1.0, 0.30, 0.78, 0.65 + 0.35 * pulse), 3.0)
				draw_arc(zp, zr * clampf(1.0 - warn / 0.6, 0.1, 1.0), 0.0, TAU, 48, Color(0.86, 0.42, 0.95, 0.85), 2.0)
				for k in range(6):
					var ang: float = float(k) * TAU / 6.0 + _bg_phase * 0.9
					draw_line(zp + Vector2(cos(ang), sin(ang)) * zr * 0.45, zp + Vector2(cos(ang), sin(ang)) * zr * 0.92, Color(0.62, 0.26, 0.86, 0.66), 2.0)
				var fz: Font = ThemeDB.fallback_font
				draw_set_transform_matrix(Transform2D.IDENTITY)
				var zscr: Vector2 = camera.world_to_screen(zp, size)
				draw_string(fz, zscr + Vector2(-64, -14), "⚠ 天魔污染领域预警", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.55, 0.86))
				draw_set_transform_matrix(xf)
			else:
				draw_circle(zp, zr, Color(0.16, 0.03, 0.22, 0.32 + 0.06 * pulse))
				draw_circle(zp, zr * 0.7, Color(0.28, 0.06, 0.38, 0.26 + 0.06 * sin(_bg_phase * 5.0)))
				draw_arc(zp, zr, 0.0, TAU, 56, Color(0.72, 0.30, 0.92, 0.72), 2.5)
				for k in range(5):
					var a2: float = float(k) * TAU / 5.0 - _bg_phase * 1.3
					draw_circle(zp + Vector2(cos(a2), sin(a2)) * zr * 0.66, 11.0, Color(0.20, 0.04, 0.28, 0.50))
					draw_arc(zp + Vector2(cos(a2), sin(a2)) * zr * 0.66, 13.0, 0.0, TAU, 16, Color(0.70, 0.36, 0.90, 0.68), 1.5)
		elif warn > 0.0:
			draw_arc(zp, zr, 0.0, TAU, 48, Color(zcol.r, zcol.g, zcol.b, 0.85), 2.0)
			draw_circle(zp, zr, Color(zcol.r, zcol.g, zcol.b, 0.08))
		else:
			draw_circle(zp, zr, Color(zcol.r, zcol.g, zcol.b, 0.16 + 0.04 * sin(_bg_phase * 6.0)))
			draw_arc(zp, zr, 0.0, TAU, 48, Color(zcol.r, zcol.g, zcol.b, 0.55), 1.5)
	# 投射物
	for raw_p in snapshot.get("projectiles", []):
		if typeof(raw_p) != TYPE_DICTIONARY:
			continue
		var p: Dictionary = raw_p
		if p.has("owner_id") and p.has("velocity"):
			_draw_projectile(p)
	# 战斗者
	for raw_c in snapshot.get("combatants", []):
		if typeof(raw_c) != TYPE_DICTIONARY:
			continue
		_draw_combatant(raw_c)
	# 伤害数字（只读取真实伤害事件）
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_draw_damage_numbers()
	# 屏幕空间顶部信息
	var f: Font = ThemeDB.fallback_font
	var t: float = float(snapshot.get("time", 0.0))
	var mode_txt: String = "观战模式 · 玩家不可操作"
	if view_mode == "replay":
		mode_txt = "只读回放 · 不产生任何奖励/结算"
	elif view_mode == "result":
		mode_txt = "战斗结果"
	draw_rect(Rect2(0, 0, size.x, 34), Color(0.02, 0.03, 0.05, 0.72))
	var title_extra: String = ""
	var barrier_info: Dictionary = {}
	for raw_bc in snapshot.get("combatants", []):
		if typeof(raw_bc) == TYPE_DICTIONARY and bool(raw_bc.get("is_barrier", false)):
			barrier_info = raw_bc
			break
	if not barrier_info.is_empty():
		title_extra += " ｜ 结界 %d/%d" % [int(barrier_info.get("current_hp", 0)), int(barrier_info.get("max_hp", 1))]
	var ws: Dictionary = snapshot.get("wave_state", {}) if typeof(snapshot.get("wave_state", {})) == TYPE_DICTIONARY else {}
	if not ws.is_empty() or str(snapshot.get("objective", "")) == "defend_barrier":
		var total_w: int = int(ws.get("total", (snapshot.get("waves", []) as Array).size() if typeof(snapshot.get("waves", [])) == TYPE_ARRAY else 0))
		if total_w <= 0:
			total_w = int((snapshot.get("waves", []) as Array).size()) if typeof(snapshot.get("waves", [])) == TYPE_ARRAY else 0
		var cur_w: int = maxi(1, int(ws.get("spawned_count", 0))) if total_w > 0 else 1
		title_extra += " ｜ 波次 %d/%d" % [cur_w, maxi(total_w, cur_w)]
		if bool(ws.get("pending", false)) and not bool(ws.get("all_spawned", false)):
			title_extra += "（下一波 %.1fs）" % maxf(0.0, float(ws.get("next_delay", 0.0)))
	draw_string(f, Vector2(16, 23), "战斗 %s · 用时 %.2fs%s" % [str(snapshot.get("battle_id", "")), t, title_extra], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.86, 0.90, 0.98))
	draw_string(f, Vector2(size.x - 320, 23), mode_txt, HORIZONTAL_ALIGNMENT_LEFT, 300, 13, Color(0.96, 0.78, 0.44) if view_mode != "replay" else Color(0.55, 0.9, 0.8))

func _draw_projectile(p: Dictionary) -> void:
	var pos: Vector2 = _to_vec2(p.get("position", {}))
	var vel: Vector2 = _to_vec2(p.get("velocity", {}))
	var team_i: int = int(p.get("team_id", 0))
	var col: Color = TEAM_COLORS[clampi(team_i, 0, 1)]
	var dir: Vector2 = vel.normalized() if vel.length() > 0.01 else Vector2.RIGHT
	var vis: Dictionary = p.get("visual_ref", {}) if typeof(p.get("visual_ref", {})) == TYPE_DICTIONARY else {}
	var is_miasma: bool = str(vis.get("shape", "")) == "miasma_orb" or str(p.get("skill_id", "")) == "demon_qi_strike" or str(p.get("skill_id", "")).find("demon") >= 0
	if is_miasma:
		# 紫黑魔气球：拖尾粒子 + 暗紫光晕
		for k in range(4):
			var bp: Vector2 = pos - dir * (18.0 + float(k) * 13.0)
			draw_circle(bp, maxf(2.0, 7.0 - float(k) * 1.2), Color(0.34, 0.10, 0.52, 0.36 - float(k) * 0.06))
		draw_circle(pos, maxf(7.0, float(p.get("radius", 6.0)) * 1.8), Color(0.42, 0.12, 0.66, 0.32))
		draw_circle(pos, maxf(3.5, float(p.get("radius", 6.0))), Color(0.62, 0.30, 0.90, 0.98))
		draw_circle(pos, maxf(2.0, float(p.get("radius", 6.0)) * 0.5), Color(0.98, 0.82, 1.0, 0.9))
		draw_arc(pos, maxf(5.0, float(p.get("radius", 6.0)) * 1.3), 0.0, TAU, 16, Color(0.86, 0.48, 1.0, 0.72), 1.5)
		return
	var tail: Vector2 = pos - dir * 18.0
	draw_line(tail, pos, Color(col.r, col.g, col.b, 0.35), 3.0)
	var rad: float = maxf(3.0, float(p.get("radius", 6.0)))
	draw_circle(pos, rad, Color(col.r, col.g, col.b, 0.95))
	draw_circle(pos, rad * 0.55, Color(1, 1, 1, 0.8))
	if str(p.get("skill_id", "")).find("poison") >= 0 or str(p.get("status_effect", "")) == "poison":
		draw_circle(pos, rad * 1.5, Color(0.45, 0.95, 0.4, 0.25))

func _school_color(school: String) -> Color:
	return SCHOOL_COLORS.get(school, Color(0.86, 0.88, 0.92))

func _draw_combatant(c: Dictionary) -> void:
	var pos: Vector2 = _to_vec2(c.get("position", {}))
	var team_i: int = int(c.get("team_id", 0))
	var team_col: Color = TEAM_COLORS[clampi(team_i, 0, 1)]
	var school: String = str(c.get("school", "sword"))
	var scol: Color = _school_color(school)
	if bool(c.get("is_demon", false)):
		scol = Color(1.0, 0.42, 0.78) if bool(c.get("is_boss", false)) else Color(0.72, 0.42, 1.0)
	elif bool(c.get("is_training_dummy", false)):
		scol = Color(0.76, 0.66, 0.48)
	var alive: bool = bool(c.get("alive", true))
	var escaped: bool = bool(c.get("escaped", false))
	var rad: float = float(c.get("radius", 18.0))
	var alpha: float = 1.0 if alive and not escaped else 0.36
	# 神域结界：真实可被攻击的防守目标
	if bool(c.get("is_barrier", false)):
		var bcol: Color = Color(0.38, 0.82, 1.0, alpha)
		var pulse_b: float = 0.5 + 0.5 * sin(_bg_phase * 3.0)
		draw_circle(pos, rad + 10.0, Color(0.20, 0.48, 0.78, 0.14 + 0.06 * pulse_b))
		draw_arc(pos, rad + 8.0 + pulse_b * 3.0, 0.0, TAU, 40, Color(0.50, 0.88, 1.0, 0.75 * alpha), 3.0)
		draw_arc(pos, rad, 0.0, TAU, 40, Color(0.72, 0.95, 1.0, 0.9 * alpha), 2.5)
		draw_circle(pos, rad * 0.72, Color(0.14, 0.34, 0.58, 0.55 * alpha))
		for k in range(6):
			var ang_b: float = float(k) * TAU / 6.0 + _bg_phase * 0.5
			var p1: Vector2 = pos + Vector2(cos(ang_b), sin(ang_b)) * rad * 0.36
			var p2: Vector2 = pos + Vector2(cos(ang_b), sin(ang_b)) * rad * 0.84
			draw_line(p1, p2, Color(0.74, 0.95, 1.0, 0.7 * alpha), 2.0)
		if not alive:
			draw_line(pos + Vector2(-rad, -rad), pos + Vector2(rad, rad), Color(1, 0.3, 0.3, 0.9), 3.0)
			draw_line(pos + Vector2(rad, -rad), pos + Vector2(-rad, rad), Color(1, 0.3, 0.3, 0.9), 3.0)
		var scr_b: Vector2 = camera.world_to_screen(pos, size)
		draw_set_transform_matrix(Transform2D.IDENTITY)
		var fb: Font = ThemeDB.fallback_font
		var bname: String = str(c.get("name", "神域结界"))
		var bname_w: float = fb.get_string_size(bname, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(fb, scr_b + Vector2(-bname_w * 0.5, -float(rad) * float(camera.get_transform_for(size)["scale"]) - 20.0), bname, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.72, 0.94, 1.0, alpha))
		var b_ratio: float = clampf(float(c.get("current_hp", 0)) / maxf(1.0, float(c.get("max_hp", 1))), 0.0, 1.0)
		var bbar_w: float = 110.0
		draw_rect(Rect2(scr_b.x - bbar_w * 0.5 - 1, scr_b.y + 30, bbar_w + 2, 9), Color(0, 0, 0, 0.72))
		draw_rect(Rect2(scr_b.x - bbar_w * 0.5, scr_b.y + 31, bbar_w * b_ratio, 7), Color(0.38, 0.82, 1.0, 0.95))
		draw_string(fb, Vector2(scr_b.x - bbar_w * 0.5, scr_b.y + 54), "耐久 %d/%d" % [int(c.get("current_hp", 0)), int(c.get("max_hp", 1))], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.74, 0.9, 1.0, 0.9))
		draw_set_transform_matrix(_current_xf)
		return
	# 腐化者紫黑魔气（按腐化阶段/魔化技能/魔气暴露/状态效果显示）
	var cpref: Dictionary = c.get("combat_preferences", {}) if typeof(c.get("combat_preferences", {})) == TYPE_DICTIONARY else {}
	var corr_stage: int = int(cpref.get("corruption_stage", 0))
	var has_demon_status: bool = false
	var effects_for_aura = c.get("active_status_effects", [])
	if typeof(effects_for_aura) == TYPE_ARRAY:
		for raw_s in effects_for_aura:
			if typeof(raw_s) == TYPE_DICTIONARY:
				var sid_a: String = str(raw_s.get("status_id", ""))
				if sid_a in ["demon_qi", "demon_berserk", "demon_possession"]:
					has_demon_status = true
	var has_demon_skill: bool = typeof(c.get("corrupted_skills", [])) == TYPE_ARRAY and not (c.get("corrupted_skills", []) as Array).is_empty()
	var corr_level: int = corr_stage
	if corr_level <= 0 and (has_demon_skill or has_demon_status or float(c.get("corruption_exposure", 0.0)) > 0.0):
		corr_level = 1
	if corr_level > 0 and alive and not escaped:
		var aura_r: float = rad + 9.0 + float(mini(corr_level, 4)) * 3.0 + 2.5 * sin(_bg_phase * 3.2)
		draw_circle(pos, aura_r, Color(0.16, 0.03, 0.24, 0.34 + 0.05 * float(mini(corr_level, 4))))
		for k in range(3 + corr_level):
			var aa: float = _bg_phase * (1.1 + 0.17 * float(k)) + float(k) * TAU / float(3 + corr_level)
			var ao: Vector2 = pos + Vector2(cos(aa), sin(aa)) * (rad + 5.0)
			draw_circle(ao, 5.0 + float(k % 3) * 1.3, Color(0.30, 0.07, 0.42, 0.34))
			draw_arc(ao, 7.0, aa, aa + PI * 1.2, 10, Color(0.66, 0.28, 0.88, 0.56), 1.4)
		draw_arc(pos, rad + 5.0 + float(mini(corr_level, 4)) * 2.0, -0.6, PI * 0.9, 20, Color(0.58, 0.20, 0.80, 0.72), 2.0)
		if bool(c.get("demon_berserk_triggered", false)) and corr_level >= 1:
			draw_arc(pos, rad + 16.0, 0.0, TAU, 30, Color(1.0, 0.26, 0.42, 0.55 + 0.25 * sin(_bg_phase * 9.0)), 2.0)
	# 阴影
	draw_circle(pos + Vector2(0, rad * 0.75), rad * 0.9, Color(0, 0, 0, 0.35 * alpha))
	# 队伍环
	draw_arc(pos, rad + 6.0, 0.0, TAU, 32, Color(team_col.r, team_col.g, team_col.b, 0.9 * alpha), 2.5)
	if bool(c.get("life_guard_active", false)):
		draw_arc(pos, rad + 11.0, 0.0, TAU, 36, Color(0.5, 0.95, 1.0, 0.75), 2.0)
	elif bool(c.get("life_guard_triggered", false)):
		draw_arc(pos, rad + 11.0, 0.0, TAU, 36, Color(0.3, 0.55, 0.65, 0.4), 1.5)
	# 护盾
	if float(c.get("shield", 0.0)) > 0.0:
		draw_arc(pos, rad + 3.0, 0.0, TAU, 28, Color(0.9, 0.85, 0.45, 0.85 * alpha), 3.0)
	# 身体与流派徽记
	draw_circle(pos, rad, Color(scol.r * 0.65, scol.g * 0.65, scol.b * 0.65, alpha))
	_draw_school_emblem(pos, rad, school, scol, alpha)
	if not alive:
		draw_line(pos + Vector2(-rad, -rad), pos + Vector2(rad, rad), Color(1, 0.3, 0.3, 0.9), 3.0)
		draw_line(pos + Vector2(rad, -rad), pos + Vector2(-rad, rad), Color(1, 0.3, 0.3, 0.9), 3.0)
	elif escaped:
		draw_arc(pos, rad + 2.0, 0.0, TAU, 24, Color(0.9, 0.9, 0.9, 0.7), 2.0)
	# 施法条
	var pc = c.get("pending_cast", {})
	if typeof(pc) == TYPE_DICTIONARY and not (pc as Dictionary).is_empty():
		var rem: float = float(pc.get("remaining", 0.0))
		var frac: float = clampf(1.0 - rem / 0.8, 0.0, 1.0)
		draw_rect(Rect2(pos.x - 24, pos.y - rad - 16, 48, 4), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(pos.x - 24, pos.y - rad - 16, 48 * frac, 4), Color(0.95, 0.82, 0.4, 0.95))
	# 状态标记（在屏幕空间绘制文字，保持可读）
	var scr: Vector2 = camera.world_to_screen(pos, size)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var f: Font = ThemeDB.fallback_font
	var label: String = str(c.get("name", c.get("character_id", "")))
	var name_w: float = f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(f, scr + Vector2(-name_w * 0.5, -float(rad) * float(camera.get_transform_for(size)["scale"]) - 22.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.94, 0.95, 0.98, alpha))
	var hp_ratio: float = clampf(float(c.get("current_hp", 0)) / maxf(1.0, float(c.get("max_hp", 1))), 0.0, 1.0)
	var mp_ratio: float = clampf(float(c.get("current_mp", 0)) / maxf(1.0, float(c.get("max_mp", 1))), 0.0, 1.0)
	var bar_w: float = 58.0
	var bx: float = scr.x - bar_w * 0.5
	var by: float = scr.y + float(rad) * float(camera.get_transform_for(size)["scale"]) + 8.0
	draw_rect(Rect2(bx - 1, by - 1, bar_w + 2, 9), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(bx, by, bar_w * hp_ratio, 5), Color(0.34, 0.86, 0.48, 0.95) if team_i == 0 else Color(0.95, 0.42, 0.38, 0.95))
	draw_rect(Rect2(bx, by + 6, bar_w * mp_ratio, 3), Color(0.36, 0.62, 0.96, 0.95))
	# 状态文字与状态图标
	var status_txt: String = _status_text(c)
	if status_txt != "":
		draw_string(f, Vector2(scr.x - bar_w * 0.5, by + 23), status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.86, 0.92, 0.72, 0.95))
	_draw_status_icons(c, Vector2(bx, by - 15))
	var ai_txt: String = str(c.get("ai_state", ""))
	if ai_txt != "":
		draw_string(f, Vector2(scr.x + bar_w * 0.5 + 4, by + 8), ai_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.6, 0.7, 0.85, 0.7))
	draw_set_transform_matrix(_current_xf)

func _draw_school_emblem(pos: Vector2, rad: float, school: String, col: Color, alpha: float) -> void:
	var c := Color(col.r, col.g, col.b, alpha)
	match school:
		"sword":
			# 剑形菱形
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(0, -rad * 0.72), pos + Vector2(rad * 0.24, 0),
				pos + Vector2(0, rad * 0.72), pos + Vector2(-rad * 0.24, 0)
			]), c)
			draw_line(pos + Vector2(-rad * 0.34, rad * 0.34), pos + Vector2(rad * 0.34, rad * 0.34), c, 2.0)
		"body":
			# 六边形护甲
			var pts := PackedVector2Array()
			for i in range(6):
				var a: float = float(i) * TAU / 6.0 + PI / 6.0
				pts.append(pos + Vector2(cos(a), sin(a)) * rad * 0.62)
			draw_colored_polygon(pts, c)
			draw_arc(pos, rad * 0.28, 0.0, TAU, 16, Color(0.2, 0.14, 0.08, alpha), 2.0)
		"mage":
			# 四芒星
			var pts2 := PackedVector2Array()
			for i in range(8):
				var a2: float = float(i) * TAU / 8.0
				var rr: float = rad * (0.66 if i % 2 == 0 else 0.26)
				pts2.append(pos + Vector2(cos(a2), sin(a2)) * rr)
			draw_colored_polygon(pts2, c)
		"poison":
			# 毒滴与气泡
			draw_circle(pos, rad * 0.42, c)
			draw_circle(pos + Vector2(rad * 0.16, -rad * 0.42), rad * 0.18, c)
			draw_circle(pos + Vector2(-rad * 0.26, -rad * 0.2), rad * 0.12, c)
		_:
			draw_circle(pos, rad * 0.46, c)

func _status_text(c: Dictionary) -> String:
	var parts: Array = []
	var effects = c.get("active_status_effects", [])
	if typeof(effects) == TYPE_ARRAY:
		for raw in effects:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var sid: String = str(raw.get("status_id", ""))
			var stacks: int = int(raw.get("stacks", 1))
			match sid:
				"poison": parts.append("毒×%d" % stacks)
				"slow": parts.append("缓")
				"stun": parts.append("晕")
				"demon_qi": parts.append("魔气×%d" % stacks)
				"demon_berserk": parts.append("魔化狂暴")
				"demon_possession": parts.append("天魔附体")
				_: parts.append(str(raw.get("name", sid)))
	if bool(c.get("life_guard_active", false)):
		parts.append("护命")
	if float(c.get("shield", 0.0)) > 0.0:
		parts.append("盾%d" % int(c.get("shield", 0.0)))
	return " ".join(parts)

func _draw_status_icons(c: Dictionary, origin: Vector2) -> void:
	var effects = c.get("active_status_effects", [])
	if typeof(effects) != TYPE_ARRAY:
		return
	var f: Font = ThemeDB.fallback_font
	var i: int = 0
	for raw in effects:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var sid: String = str(raw.get("status_id", ""))
		var glyph: String = ""
		var col: Color = Color(0.72, 0.82, 0.90)
		match sid:
			"poison": glyph = "毒"; col = Color(0.36, 0.82, 0.36)
			"slow": glyph = "缓"; col = Color(0.42, 0.62, 0.92)
			"stun": glyph = "晕"; col = Color(0.94, 0.80, 0.30)
			"demon_qi": glyph = "魔"; col = Color(0.58, 0.24, 0.86)
			"demon_berserk": glyph = "狂"; col = Color(0.94, 0.24, 0.40)
			"demon_possession": glyph = "附"; col = Color(1.0, 0.30, 0.82)
		if glyph == "" or i >= 6:
			continue
		var p: Vector2 = origin + Vector2(float(i) * 15.0, 0.0)
		draw_circle(p, 6.5, Color(col.r * 0.36, col.g * 0.32, col.b * 0.40, 0.95))
		draw_arc(p, 6.5, 0.0, TAU, 14, col, 1.5)
		draw_string(f, p + Vector2(-5.0, 4.0), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.96))
		i += 1

func _draw_damage_numbers() -> void:
	var snap_time: float = float(snapshot.get("time", 0.0))
	var pos_by_id: Dictionary = {}
	for c in snapshot.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY:
			pos_by_id[str(c.get("character_id", ""))] = c.get("position", {})
	var f: Font = ThemeDB.fallback_font
	# 腐化特殊技能/状态浮动提示（来自真实 status_events）
	var status_events = snapshot.get("status_events", [])
	if typeof(status_events) == TYPE_ARRAY:
		for raw_se in status_events:
			if typeof(raw_se) != TYPE_DICTIONARY:
				continue
			var se: Dictionary = raw_se
			var kind: String = str(se.get("kind", ""))
			var age_se: float = snap_time - float(se.get("time", 0.0))
			if age_se < 0.0 or age_se > 1.5:
				continue
			var tid_se: String = str(se.get("target_id", se.get("actor_id", "")))
			if not pos_by_id.has(tid_se):
				continue
			var wp_se: Vector2 = _to_vec2(pos_by_id[tid_se]) + Vector2(0, -44.0 - age_se * 24.0)
			var scr_se: Vector2 = camera.world_to_screen(wp_se, size)
			var a_se: float = clampf(1.0 - age_se / 1.5, 0.0, 1.0)
			if kind == "corruption_phase_change":
				draw_string(f, scr_se + Vector2(-70, 0), "天魔附体·技能异变!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.42, 0.88, a_se))
			elif kind == "corruption_berserk":
				draw_string(f, scr_se + Vector2(-38, 0), "魔化狂暴!", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.32, 0.38, a_se))
			elif kind == "corruption_exposure" and age_se < 0.45:
				draw_string(f, scr_se + Vector2(22, 8), "+魔气", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.76, 0.44, 0.98, a_se))
	for raw in snapshot.get("damage_events", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var ev: Dictionary = raw
		var age: float = snap_time - float(ev.get("time", 0.0))
		if age < 0.0 or age > 1.1:
			continue
		var tid: String = str(ev.get("defender_id", ""))
		if not pos_by_id.has(tid):
			continue
		var wp: Vector2 = _to_vec2(pos_by_id[tid]) + Vector2(0, -30.0 - age * 38.0)
		var scr: Vector2 = camera.world_to_screen(wp, size)
		var a: float = clampf(1.0 - age / 1.1, 0.0, 1.0)
		if bool(ev.get("dodged", false)):
			draw_string(f, scr + Vector2(-14, 0), "闪避", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.75, 0.8, 0.88, a))
			continue
		var txt: String = ""
		var col: Color = Color(1.0, 0.94, 0.86, a)
		if bool(ev.get("life_guard_triggered", false)):
			txt = "护命!"
			col = Color(0.5, 0.95, 1.0, a)
		elif bool(ev.get("dot", false)):
			txt = "-%d" % int(ev.get("final_damage", 0))
			col = Color(0.74, 0.46, 0.98, a) if str(ev.get("status_id", ev.get("skill_id", ""))) == "demon_qi" else Color(0.55, 0.95, 0.45, a)
		elif int(ev.get("final_damage", 0)) > 0:
			txt = "-%d" % int(ev.get("final_damage", 0))
			if bool(ev.get("crit", false)):
				txt = "暴击 -%d" % int(ev.get("final_damage", 0))
				col = Color(1.0, 0.82, 0.28, a)
		if txt != "":
			draw_string(f, scr + Vector2(-18, 0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14 if bool(ev.get("crit", false)) else 12, col)
