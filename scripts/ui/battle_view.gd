class_name BattleView
extends Control
## 原创 2D 竞技场绘制：只读展示 CombatSimulation 的真实状态（位置/投射物/区域/状态/伤害），
## 不修改任何战斗数值，也不接受玩家对战斗的操作指令。

var snapshot: Dictionary = {}
var _portrait_world: WorldInstance
var camera: BattleCamera = null
var view_mode: String = "live"   # live / replay / result
var host_id: String = ""
var _bg_phase: float = 0.0
var _current_xf: Transform2D = Transform2D.IDENTITY
var _labels: Array[Rect2] = []
var _damage_sfx_time: float = -1.0
var _damage_sfx_total: int = 0
var _damage_sfx_battle_id: String = ""
var _last_hit_sfx_msec: int = -1000

const DAMAGE_SFX_MIN_INTERVAL_MSEC := 70
const DAMAGE_SFX_PITCH_VARIATION := 0.08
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

func set_snapshot(snap: Dictionary, mode: String = "live", world: WorldInstance = null) -> void:
	_portrait_world = world
	snapshot = snap
	_bg_phase = float(snap.get("time",0))
	view_mode = mode
	_dispatch_damage_sfx(snap)
	queue_redraw()

## 只读演出：为快照里新出现的命中事件播放打击音。不改动战斗数据。
func _dispatch_damage_sfx(snap: Dictionary) -> void:
	var events = snap.get("damage_events", [])
	if typeof(events) != TYPE_ARRAY:
		_damage_sfx_total = 0
		return
	var snap_time: float = float(snap.get("time", 0.0))
	var battle_id: String = str(snap.get("battle_id", ""))
	var battle_changed: bool = battle_id != "" and battle_id != _damage_sfx_battle_id
	if snap_time < _damage_sfx_time or battle_changed:
		_damage_sfx_total = 0
		_last_hit_sfx_msec = -1000
	_damage_sfx_time = snap_time
	_damage_sfx_battle_id = battle_id
	var total: int = int(snap.get("damage_event_total", events.size()))
	if total < _damage_sfx_total:
		_damage_sfx_total = 0
	var new_count: int = total - _damage_sfx_total
	_damage_sfx_total = total
	if new_count <= 0:
		return
	var start_index: int = maxi(0, events.size() - new_count)
	for index in range(start_index, events.size()):
		var ev = events[index]
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		if bool(ev.get("dodged", false)) or bool(ev.get("dot", false)):
			continue
		if float(ev.get("final_damage", 0.0)) <= 0.0:
			continue
		var now: int = Time.get_ticks_msec()
		if now - _last_hit_sfx_msec < DAMAGE_SFX_MIN_INTERVAL_MSEC:
			continue
		_last_hit_sfx_msec = now
		if bool(ev.get("crit", false)):
			AudioManager.play_sfx("attack", DAMAGE_SFX_PITCH_VARIATION)
		AudioManager.play_sfx("hit", DAMAGE_SFX_PITCH_VARIATION)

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
	_landscape(xf,arena_size)
	draw_set_transform_matrix(xf)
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
		if not zdanger:
			zcol = _ink(str(z.skill_id),zcol)
			_zone_art(z,zp,zr,zcol,warn)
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
	_effects()
	# 战斗者
	_labels.clear()
	var ordered: Array = snapshot.get("combatants", []).duplicate()
	ordered.sort_custom(func(a,b):return _to_vec2(a.position).y<_to_vec2(b.position).y)
	for raw_c in ordered:
		if typeof(raw_c) != TYPE_DICTIONARY:
			continue
		_draw_combatant(raw_c)
	# 伤害数字（只读取真实伤害事件）
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_draw_damage_numbers()
	# 屏幕空间顶部信息
	var f: Font = ThemeDB.fallback_font
	var t: float = float(snapshot.get("time", 0.0))
	var mode_txt: String = "实时观战"
	if view_mode == "replay":
		mode_txt = "镜中切磋" if snapshot.get("battle_id","") == "practice" else "战斗回放"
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
	if str(snapshot.get("objective", "")) == "defend_barrier":
		var total_w: int = int(ws.get("total", (snapshot.get("waves", []) as Array).size() if typeof(snapshot.get("waves", [])) == TYPE_ARRAY else 0))
		if total_w <= 0:
			total_w = int((snapshot.get("waves", []) as Array).size()) if typeof(snapshot.get("waves", [])) == TYPE_ARRAY else 0
		var cur_w: int = maxi(1, int(ws.get("spawned_count", 0))) if total_w > 0 else 1
		title_extra += " ｜ 波次 %d/%d" % [cur_w, maxi(total_w, cur_w)]
		if bool(ws.get("pending", false)) and not bool(ws.get("all_spawned", false)):
			title_extra += "（下一波 %.1fs）" % maxf(0.0, float(ws.get("next_delay", 0.0)))
	draw_string(f, Vector2(16, 23), "交锋  ·  %.1f 秒%s" % [t, title_extra], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.86, 0.90, 0.98))
	draw_string(f, Vector2(size.x - 135, 23), mode_txt, HORIZONTAL_ALIGNMENT_RIGHT, 120, 13, Color(0.96, 0.78, 0.44) if view_mode != "replay" else Color(0.55, 0.9, 0.8))

	_banter(t)

var encounter:Dictionary = {}

func _banter(t:float) -> void:
	var pair := [ {}, {} ]
	for unit in snapshot.combatants:
		if not unit.alive or unit.escaped or unit.is_barrier or unit.get("is_training_dummy",false):
			continue
		var side := clampi(int(unit.team_id),0,1)
		if pair[side].is_empty():
			pair[side]=unit
	if pair[0].is_empty() or pair[1].is_empty(): return
	var beat:=int(t/2.7)
	if fmod(t,2.7)>2.28 or beat>7: return
	var who:=1-beat%2
	var actor:Dictionary=pair[who]
	var lines:=["先接我这一招！","那就看看谁先露出破绽。","你看的是虚招。","好险，差点就上了你的当。","还没结束！","我已经看清你的路数了。","再来！","就用这一招分胜负。"]
	var line:String=lines[beat]
	if beat<2 and not encounter.is_empty():
		line=str(encounter.during[beat])
	elif actor.is_demon:
		line=["这道结界，能撑到何时？","你护不住他们。","随我堕入深渊！","再无退路了！"][beat%4]
	elif float(actor.current_hp)/maxf(1,actor.max_hp)<0.3:
		line="还能撑住……别小看我。" if beat%3 else "只剩最后一次机会了！"
	elif beat==0:
		line={"mage":"且看你如何破我的阵。","poison":"这阵风，你可闻见了？","sword":"剑已出鞘，请赐教。","body":"来，试试我的拳！"}.get(actor.school,line)
	elif beat==1 and pair[1].is_demon:
		line="阵眼在后面，不能退！"
	var speaker:=str(actor.name)
	var font:=get_theme_default_font()
	var wide:=minf(size.x-24,88+font.get_string_size(speaker+line,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)
	var y:=size.y-54 if _to_vec2(actor.position).y<270 else 42.
	var rect:=Rect2((size.x-wide)*0.5,y,wide,39)
	draw_rect(rect,Color("081723eb"))
	draw_rect(rect,Color("bb965e"),false,1)
	draw_rect(Rect2(rect.position,Vector2(4,39)),TEAM_COLORS[who])
	draw_string(font,rect.position+Vector2(8,26),speaker+"  ·  "+line,HORIZONTAL_ALIGNMENT_CENTER,wide-16,16,Color("fff0c9"))

func _draw_projectile(p: Dictionary) -> void:
	var pos: Vector2 = _to_vec2(p.get("position", {}))
	var vel: Vector2 = _to_vec2(p.get("velocity", {}))
	var team_i: int = int(p.get("team_id", 0))
	var col: Color = TEAM_COLORS[clampi(team_i, 0, 1)]
	var dir: Vector2 = vel.normalized() if vel.length() > 0.01 else Vector2.RIGHT
	var id := str(p.skill_id)
	col = _ink(id,col)
	_glow(pos,22,col)
	for i in 18:
		var t := fposmod(i*0.317 + float(snapshot.time)*2.7,1.0)
		var q := pos-dir*75*t+dir.orthogonal()*sin(i*3.7)*12*t
		_pixel(q,5*(1-t)+1,Color(col,1-t))
	if id in ["liuguang_3","qingfeng_qi"]:
		for j in range(-8,9):
			var q := pos + dir.orthogonal()*j*3 - dir*absf(j*j)*0.32
			_pixel(q-dir*6,8,Color(col,0.55))
			_pixel(q,5,Color("edffff"))
	elif id == "duzhen":
		draw_line(pos-dir*36,pos,col,5)
		draw_line(pos-dir*22,pos,Color.WHITE,2)
	else:
		_pixel(pos,16,col)
		_pixel(pos-dir*3,10,Color("ffedaf") if id=="linghuo_bolt" else Color.WHITE)
		_pixel(pos+dir*5,5,Color.WHITE)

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
		var icon := BuildingView.get_building_texture("divine_barrier")
		draw_texture_rect(icon,Rect2(pos-Vector2(39,48), Vector2(78,75)),false,Color(Color.WHITE, alpha))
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
				var sid_a: String = str(raw_s.get("id", raw_s.get("status_id", "")))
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
	var pc: Dictionary = c.get("pending_cast",{})
	var t := float(snapshot.time)
	var move := _to_vec2(c.velocity).length() > 1.0
	var facing := 1 if team_i == 0 else -1
	for foe in snapshot.combatants:
		if foe.character_id == c.target_id:
			facing = 1 if _to_vec2(foe.position).x >= pos.x else -1
	var name_skill := ""
	var swing := 0.0
	for act in snapshot.get("recent_actions",[]):
		if act.get("actor_id","") != c.character_id or act.type not in ["cast_execute","basic_attack"]:
			continue
		var age := t-float(act.time)
		swing = clampf(1-age/0.36,0,1)
		if age < 0.72:
			name_skill = str(act.get("skill_name",""))
		break
	if not pc.is_empty():
		name_skill = str(pc.skill.get("name","运功"))
		swing = -0.48
		var charge := 1.0-float(pc.remaining)/maxf(0.01,float(pc.skill.get("cast_windup",0.25)))
		for j in 12:
			var point := pos + Vector2.from_angle(j*2.4+t*7)*(50-charge*27)
			_pixel(point,4,_ink(pc.skill_id,scol))
		draw_arc(pos,38,-PI/2,-PI/2+TAU*charge,36,Color("ffe697"),3)
	if float(c.shield)>0 or c.life_guard_active:
		_glow(pos,53,Color("d7ffeb"))
		draw_arc(pos,43,0,TAU,36,Color("fce795"),2.5)
	for j in 4:
		draw_rect(Rect2(pos+Vector2(-31+j*5,27+j*3),Vector2(62-j*10,4)),Color("0c172abb"))
	draw_line(pos+Vector2(-17,35),pos+Vector2(17,35),team_col,3)
	_sprite(c,pos,facing,move,swing,alpha)
	if not alive or escaped:
		return
	# 状态标记（在屏幕空间绘制文字，保持可读）
	var scr: Vector2 = camera.world_to_screen(pos, size)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var f: Font = ThemeDB.fallback_font
	var label: String = str(c.get("name","修士"))
	var zoom_scale := float(camera.get_transform_for(size).scale)
	var label_offset := 0.
	for other in snapshot.combatants:
		if other.character_id==c.character_id or not other.alive:
			continue
		var diff := (pos-_to_vec2(other.position))*zoom_scale
		if absf(diff.x)<93 and absf(diff.y)<54:
			label_offset = (1. if diff.x>0 or (diff.x==0 and team_i==1) else -1.)*(94.-absf(diff.x))*0.5
	var tx := clampf(scr.x+label_offset,56,size.x-56)
	var ty := maxf(60,scr.y-zoom_scale*(_height_for(c)-15.0))
	var label_size := Vector2(90,36 if name_skill!="" else 18)
	var title_box := Rect2(Vector2(tx-45,ty-label_size.y+4),label_size)
	for shift in [0,-94,94,-188,188]:
		var test := Rect2(title_box.position+Vector2(shift,0),label_size)
		if test.position.x<0 or test.end.x>size.x:
			continue
		var clear := true
		for used in _labels:
			if used.intersects(test):
				clear=false
				break
		if clear:
			title_box=test
			break
	_labels.append(title_box)
	if absf(title_box.get_center().x-tx)>50:
		draw_line(Vector2(title_box.get_center().x,ty+3),scr-Vector2(0,zoom_scale*40),Color(team_col,0.6),1,true)
	var name_x := title_box.get_center().x
	_caption(Vector2(name_x,ty),label,13,Color(team_col.lightened(0.42),alpha))
	if name_skill != "":
		_caption(Vector2(name_x,ty-19),name_skill,15,Color("ffe385"))
	var hp_ratio: float = clampf(float(c.get("current_hp", 0)) / maxf(1.0, float(c.get("max_hp", 1))), 0.0, 1.0)
	var mp_ratio: float = clampf(float(c.get("current_mp", 0)) / maxf(1.0, float(c.get("max_mp", 1))), 0.0, 1.0)
	var bar_w: float = 72.0
	var bx: float = tx - bar_w * 0.5
	var by: float = minf(size.y-30,scr.y + 40*zoom_scale)
	draw_rect(Rect2(bx - 1, by - 1, bar_w + 2, 9), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(bx, by, bar_w * hp_ratio, 5), Color(0.34, 0.86, 0.48, 0.95) if team_i == 0 else Color(0.95, 0.42, 0.38, 0.95))
	draw_rect(Rect2(bx, by + 6, bar_w * mp_ratio, 3), Color(0.36, 0.62, 0.96, 0.95))
	# 状态文字与状态图标
	var status_txt: String = _status_text(c)
	if status_txt != "":
		draw_string(f, Vector2(bx, by + 25), status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.86, 0.92, 0.72, 0.95))
	if snapshot.get("uses_momentum",false) and not c.is_demon:
		for n in 3:
			draw_rect(Rect2(bx+20*n,by+10,18,3),Color("ffcb67") if int(c.get("momentum",0)) > n else Color("343b45"))
	draw_set_transform_matrix(_current_xf)

func _status_text(c: Dictionary) -> String:
	var parts: Array = []
	var effects = c.get("active_status_effects", [])
	if typeof(effects) == TYPE_ARRAY:
		for raw in effects:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var sid: String = str(raw.get("id", raw.get("status_id", "")))
			var stacks: int = int(raw.get("stacks", 1))
			match sid:
				"poison": parts.append("毒×%d" % stacks)
				"slow": parts.append("缓")
				"stun": parts.append("晕")
				"demon_qi": parts.append("魔气×%d" % stacks)
				"demon_berserk": parts.append("魔化狂暴")
				"demon_possession": parts.append("天魔附体")
				"shield": pass
				_: parts.append(str(SkillDefinition.get_status_config(sid).get("name","特殊状态")))
	if bool(c.get("life_guard_active", false)):
		parts.append("护命")
	if float(c.get("shield", 0.0)) > 0.0:
		parts.append("盾%d" % int(c.get("shield", 0.0)))
	return " ".join(parts)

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
		var wp: Vector2 = _to_vec2(ev.get("impact",pos_by_id[tid])) + Vector2(81 if int(ev.get("step",0))%2 else -81, -12.0 - age * 45.0)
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
			_caption(scr,txt,17 if bool(ev.get("crit",false)) else 15,col)

func _caption(pos: Vector2, value: String, px: int, tint: Color) -> void:
	var font := get_theme_default_font()
	var point := pos.round()-Vector2(82,0)
	draw_string_outline(font,point,value,HORIZONTAL_ALIGNMENT_CENTER,164,px,5,Color("101728",tint.a))
	draw_string(font,point,value,HORIZONTAL_ALIGNMENT_CENTER,164,px,tint)

func _pixel(pos: Vector2, width: float, color: Color) -> void:
	draw_rect(Rect2((pos-Vector2.ONE*width*0.5).round(),Vector2.ONE*roundf(width)),color)

func _glow(pos: Vector2, radius: float, col: Color) -> void:
	for i in 5:
		draw_circle(pos,radius*(1.0-i*0.16),Color(col,0.065))

func _ink(id: String, fallback: Color) -> Color:
	var sk := SkillDefinition.get_skill(id)
	return Color.from_string(str(sk.get("visual_ref",{}).get("color","")),fallback)

func _zone_art(z: Dictionary, pos: Vector2, radius: float, color: Color, warn: float) -> void:
	var t := float(snapshot.time)
	if warn > 0:
		var progress := 1.0-warn/maxf(0.01,float(z.skill.get("zone_warning",0.4)))
		draw_arc(pos,radius,-PI/2,-PI/2+progress*TAU,64,Color("ffaf76"),5)
		return
	for i in 24:
		var phase := fposmod(t*1.7+i*0.237,1.0)
		var q := pos+Vector2.from_angle(i*2.4+t*0.24)*radius*(0.2+0.72*fposmod(i*0.417,1.0))
		if z.skill_id in ["shigu_mist","wandu_shixin"]:
			_pixel(q-Vector2(0,phase*38),12-phase*9,Color(color,0.85-phase*0.7))
		elif z.skill_id == "jiuxiao_lei_yu" and i%5==0:
			var last := q
			for k in range(1,8):
				var b := q-Vector2(sin(k*4.8+i+floor(t*12))*14,18*k)
				draw_line(last,b,Color(color,0.45),7)
				draw_line(last,b,Color(Color.WHITE,1.0-phase),2.5)
				last = b
		elif z.skill_id == "bingfeng_array":
			var height := 18+sin(phase*PI)*23
			draw_colored_polygon(PackedVector2Array([q-Vector2(6,0),q-Vector2(0,height),q+Vector2(6,0)]),Color(color,0.6))
			draw_line(q,q-Vector2(0,height),Color("e5ffff"),1.5)
		elif i%2 == 0:
			var start := q + Vector2(15,-96)*(1-phase)
			draw_line(start,start+Vector2(-5,32),Color(color,0.7),6)
			draw_line(start,start+Vector2(-5,32),Color.WHITE,2)
			draw_line(start-Vector2(8,0),start+Vector2(8,0),color,3)

func _effects() -> void:
	var t := float(snapshot.time)
	for act in snapshot.get("recent_actions",[]):
		var age := t-float(act.time)
		if age > 0.38:
			continue
		var frac := age/0.38
		var color := _ink(str(act.get("skill_id","")),Color("ffdc87"))
		if act.type == "dash":
			var start := _to_vec2(act.from)
			var dest := _to_vec2(act.to)
			for i in 38:
				_pixel(start.lerp(dest,i/38.0)+Vector2(0,sin(i*2.6)*16),7,Color(color,1-frac))
		elif act.type in ["cast_execute","basic_attack"] and act.has("origin"):
			var p := _to_vec2(act.origin)
			var dir := _to_vec2(act.direction)
			var kind := str(act.get("skill_type","melee"))
			if kind in ["melee","aoe_self","buff"]:
				var r := (65+frac*42) if kind=="melee" else (32+frac*102)
				var span := 1.3 if kind=="melee" else PI
				for j in 48:
					var q := p + Vector2.from_angle(dir.angle()+span*(j/24.0-1.0))*r
					_pixel(q,9,Color(color,1-frac))
					_pixel(q+dir*4,4,Color(Color.WHITE,1-frac))
	for ev in snapshot.damage_events:
		var age := t-float(ev.get("time",0))
		if age > 0.33 or not ev.has("impact") or ev.get("dodged",false):
			continue
		var p := _to_vec2(ev.impact)
		var col := _ink(str(ev.get("skill_id","")),Color("ffc46a"))
		for k in 18:
			var q := p + Vector2.from_angle(2.4*k)*(6+age*(80+(k%4)*58))+Vector2(0,age*age*230)
			_pixel(q,7-age*13,Color(col if k%3 else Color.WHITE,1-age/0.33))

func _height_for(c: Dictionary) -> float:
	if c.is_boss:
		return 142.0
	return 113.0 if snapshot.combatants.size() <= 3 else 83.0

func _sprite(c: Dictionary,pos: Vector2,face: int,moving: bool,swing: float,alpha: float) -> void:
	var t := float(snapshot.time)
	var phase := t*14+int(hash(c.character_id))%17
	var school := str(c.school) if c.school in ["sword","body","mage","poison"] else "sword"
	if c.is_demon:
		school = "demon"
	var flash := 0.0
	var evade := 0.0
	for ev in snapshot.damage_events:
		var age := t - float(ev.time)
		if age<0 or age>0.24 or ev.get("defender_id","")!=c.character_id:
			continue
		if ev.get("dodged",false):
			evade = maxf(evade,sin(age*PI/0.24))
		elif ev.get("final_damage",0)>0:
			flash = maxf(flash,1.-age/0.24)
	var dodge: bool = c.ai_state == "Dodge"
	var strike := sin(pow(clampf(swing,0.,1.),0.52)*PI)
	var casting := swing<0
	var frame := 0
	if swing>0.16:
		frame = 1 if school=="body" else 2
	elif moving or casting:
		frame = 2 if school=="body" else 1
	if not c.alive:
		frame = 0
		strike = 0.
		flash = 0.
	var tex := PortraitComposer.fighter_texture(school, PortraitComposer.snapshot_gender(c, _portrait_world), frame)
	var h := _height_for(c)
	var w := h*tex.get_width()/tex.get_height()
	var stride := absf(sin(phase))*6 if moving else 0.
	var feet := pos+Vector2(0,34)
	var col := Color("b174ff") if c.is_demon else _school_color(school)
	var dir := _to_vec2(c.velocity).normalized()
	var lift := stride + evade*24 + strike*(14 if school=="body" else 6)
	if school=="mage":
		lift += 8+sin(t*4)*4
	var thrust := strike*18 - evade*21 - flash*10 - (6 if casting else 0)
	var angle := (0.08 if moving else 0.0)+strike*0.11-flash*0.18-evade*0.32
	if not c.alive:
		angle = -1.42
		lift = 0
		thrust = 35
	var pivot := feet+Vector2(face*thrust,-lift)
	var anchor := 0.36 if school=="sword" and frame==2 else 0.50
	var rect := Rect2(-w*anchor,-h,w,h)
	if moving and c.alive:
		for j in range(3,0,-1):
			var trail := pivot-dir*j*(16. if dodge else 8.)
			draw_set_transform_matrix(_current_xf*Transform2D(angle*face,Vector2(face,1),0,trail))
			draw_texture_rect(tex,rect,false,Color(col,(0.32 if dodge else 0.13)/j))
	draw_set_transform_matrix(_current_xf*Transform2D(angle*face,Vector2(face,1),0,pivot))
	var tone := Color("efffff") if c.team_id==0 else Color("ffe1d0")
	draw_texture_rect(tex,rect,false,Color(tone.lerp(Color(2.0,1.5,1.3),flash),alpha))
	draw_set_transform_matrix(_current_xf)
	if not c.alive:
		return
	var palm := pivot + Vector2(face*h*0.39,-h*0.6)
	if casting or (strike>0 and school in ["mage","poison"]):
		var r := 19.+4.*sin(t*9.)
		_glow(palm,32,col)
		draw_arc(palm,r,0,TAU,32,col,1.6,true)
		for i in 6:
			var a := i*PI/3+t*4
			draw_line(palm+Vector2.from_angle(a)*r,palm+Vector2.from_angle(a+TAU/3)*r,Color(col,0.75),1.4,true)
		draw_circle(palm,5,Color.WHITE)
	if strike>0 and school in ["sword","body","demon"]:
		var reach := h*(0.84 if school=="sword" else 0.64)
		for j in 23:
			var a := -1.16+(1-swing)*2.6
			var v := a-j*0.07
			var start := Vector2(cos(v)*face,sin(v))*reach
			var end := Vector2(cos(v-0.071)*face,sin(v-0.071))*reach
			var power := strike*(1.-j/23.)
			draw_line(pos+start,pos+end,Color(col,power*0.38),17*power+1,true)
			draw_line(pos+start,pos+end,Color("fff7bf",power),5*power+1,true)

func _landscape(xf: Transform2D,arena: Vector2) -> void:
	var horizon := xf.origin.y
	draw_rect(Rect2(Vector2.ZERO,size),Color("102239"))
	if horizon > 0:
		var vista := PixelTheme.texture("arena.png")
		var h := maxf(horizon, size.x * vista.get_height() / vista.get_width())
		draw_texture_rect(vista, Rect2(0,horizon-h,size.x,h),false,Color("d9c3c7"))
	draw_set_transform_matrix(xf)
	draw_rect(Rect2(-500,0,arena.x+1000,arena.y+460),Color("10182a"))
	var stone := PixelTheme.texture("dojo.png")
	draw_texture_rect(stone,Rect2(Vector2.ZERO,arena),false,Color("c1cbd8"))
	for x in range(0,int(arena.x)+1,60):
		draw_rect(Rect2(x,0,4,15),Color("142635"))
		if x%180==0:
			draw_rect(Rect2(x-6,-15,12,30),Color("141f33"))
			draw_rect(Rect2(x-6,-12,12,12),Color("ff9244"))
			draw_rect(Rect2(x-3,-10,6,8),Color("ffe99a"))
			draw_rect(Rect2(x-10,-17,20,4),Color("1d202e"))
			_glow(Vector2(x,-6),32,Color("ff9632"))
	draw_rect(Rect2(0,6,arena.x,4),Color("142436"))
	# 枫叶只依赖战斗时间，暂停和回放时与战局同步。
	for i in 16:
		var tick := float(snapshot.time)
		var x := fposmod(241.6*i+tick*34+12*sin(1.7*tick+i),arena.x)
		var y := fposmod(153.1*i+tick*23,arena.y)
		var a := Vector2.from_angle(1.3*tick+i)
		draw_line(Vector2(x,y),Vector2(x,y)+a*6,Color("ff805984"),2,true)
	for k in 48:
		var p := Vector2(fposmod(k*348.1+float(snapshot.time)*18,arena.x),fposmod(k*87.5-float(snapshot.time)*14,arena.y))
		_pixel(p,3,Color("ffcc7370"))
	draw_rect(Rect2(0,arena.y,arena.x,180),Color("0e1e2caa"))
	draw_set_transform_matrix(Transform2D.IDENTITY)
