extends SceneTree
## MVP 0.9 存档体积 / 读档性能 / 重复引用 / 残留 / 缓存上限检查（基于真实正常流程 30 步生成的 v7 存档副本）
## 运行：Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path . --script res://tests/audit_save_09.gd
## 前置：tests/audit_playthrough_09.gd 已生成 user://audit09_playthrough_save.json（本项目已生成）。
## 输出：tests/audit_save_09.json；不修改原存档（所有读取/保存使用副本 user://audit09_save_bench*.json）。

const OUT_PATH := "res://tests/audit_save_09.json"
const SRC_PATH := "user://audit09_playthrough_save.json"
const WORK_PATH := "user://audit09_save_bench.json"
const OUT_SAVE_PATH := "user://audit09_save_bench_out.json"

var main: Node
var gs: Node
var sm: Node
var wm: Node
var asc: Node
var inv: Node
var qm: Node
var ai: Node

func _initialize() -> void:
	await _run()

func _mem_mb() -> float:
	return float(OS.get_static_memory_usage()) / 1048576.0

func _peak_mb() -> float:
	return float(OS.get_static_memory_peak_usage()) / 1048576.0

func _copy(src: String, dst: String) -> int:
	if not FileAccess.file_exists(src):
		return -1
	var data: PackedByteArray = FileAccess.get_file_as_bytes(src)
	var f: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return -1
	f.store_buffer(data)
	f.close()
	return data.size()

func _text_bytes_utf8(s: String) -> int:
	return s.to_utf8_buffer().size()

func _run() -> void:
	var report: Dictionary = {"audit": "MVP 0.9 存档与读档审查", "run_utc": Time.get_datetime_string_from_system(true)}
	var copied: int = _copy(SRC_PATH, WORK_PATH)
	if copied < 0:
		print("[audit09 save] 缺少前置存档 " + SRC_PATH + "，请先运行 audit_playthrough_09.gd")
		report["error"] = "missing_source_save"
		var f0: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
		if f0 != null:
			f0.store_string(JSON.stringify(report, "  "))
			f0.close()
		quit(1)
		return
	report["source_save_copy_bytes"] = copied
	report["mem_before_load_mb"] = _mem_mb()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	gs = main.get_node("GameState")
	sm = main.get_node("SaveManager")
	wm = main.get_node("WorldManager")
	asc = main.get_node("AscensionManager")
	inv = main.get_node("InvasionManager")
	qm = main.get_node("QuestManager")
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.save_path = WORK_PATH
	var t0: int = Time.get_ticks_msec()
	var load_ok: bool = sm.load_game()
	var load_ms: int = Time.get_ticks_msec() - t0
	await process_frame
	report["load"] = {"ok": load_ok, "ms": load_ms, "mem_after_load_mb": _mem_mb(), "peak_mb_after_load": _peak_mb()}
	# 结构统计
	var worlds_summary: Array = []
	var total_personal_history: int = 0
	var total_important: int = 0
	var duplicate_important_hosts: Array = []
	var duplicate_event_worlds: Array = []
	var dead_char_count: int = 0
	var archived_count: int = wm.get_archived_worlds().size()
	var world_battle_history_total: int = 0
	var defense_results_counts: Dictionary = {}
	for w in wm.get_connected_worlds():
		var chars: Array = w.characters
		var alive_count: int = 0
		var dead_count: int = 0
		var personal_total: int = 0
		var imp_total: int = 0
		var imp_dup_total: int = 0
		for c in chars:
			if not (c is CharacterInstance):
				continue
			if c.alive:
				alive_count += 1
			else:
				dead_count += 1
			personal_total += c.personal_history.size()
			var char_imp: int = c.important_memories.size()
			imp_total += char_imp
			var texts: Dictionary = {}
			for m in c.important_memories:
				var txt: String = ""
				if typeof(m) == TYPE_DICTIONARY:
					txt = str(m.get("text", ""))
				else:
					txt = str(m)
				texts[txt] = int(texts.get(txt, 0)) + 1
			var char_dup: int = 0
			for k in texts:
				if int(texts[k]) > 1:
					char_dup += int(texts[k]) - 1
			imp_dup_total += char_dup
			if char_dup > 0:
				duplicate_important_hosts.append({"world": w.world_id, "character_id": c.character_id, "name": c.name, "important": char_imp, "unique": texts.size(), "duplicates": char_dup, "ascended": c.ascended})
		var ev_ids: Dictionary = {}
		var ev_dup: int = 0
		for ev in w.event_history:
			if typeof(ev) == TYPE_DICTIONARY:
				var eid: String = str(ev.get("event_id", ""))
				if eid != "":
					if ev_ids.has(eid):
						ev_dup += 1
					ev_ids[eid] = true
		if ev_dup > 0:
			duplicate_event_worlds.append({"world": w.world_id, "duplicate_event_ids": ev_dup, "checked_events": w.event_history.size()})
		total_personal_history += personal_total
		total_important += imp_total
		dead_char_count += dead_count
		world_battle_history_total += w.battle_history.size()
		worlds_summary.append({
			"world_id": w.world_id, "name": w.name, "stars": w.stars, "world_time": w.world_time,
			"template": w.template_id, "characters": chars.size(), "alive": alive_count, "dead_retained": dead_count,
			"personal_history_total": personal_total, "important_memories_total": imp_total,
			"important_memory_duplicates": imp_dup_total,
			"event_history_retained": w.event_history.size(),
			"event_history_cap": 600, "battle_history": w.battle_history.size(),
			"active_battle_present": not w.active_battle.is_empty(),
			"settled_battle_ids": w.settled_battle_ids.size(),
			"faith_contribution": w.faith_contribution,
			"decisions": w.decisions.size(), "ascension_state_qualified": (w.ascension_state.get("qualified_ids", []) as Array).size() if typeof(w.ascension_state) == TYPE_DICTIONARY else 0,
		})
	# 飞升者/装备/入侵引用检查
	var asc_list: Array = asc.get_all_ascended()
	var asc_ids: Dictionary = {}
	for a in asc_list:
		if a is AscendedCharacter:
			asc_ids[a.ascended_id] = true
	var formation: Dictionary = asc.get_formation()
	var formation_slots: Dictionary = formation.get("slots", {}) if typeof(formation.get("slots", {})) == TYPE_DICTIONARY else {}
	var formation_bad: Array = []
	for slot in formation_slots:
		var aid: String = str(formation_slots[slot])
		if aid != "" and not asc_ids.has(aid):
			formation_bad.append({"slot": slot, "ascended_id": aid})
	var equip_instances: Array = EquipmentManager.get_all_instances()
	var equip_bad: Array = []
	for inst in equip_instances:
		if str(inst.get("location", "")) == "equipped" and not asc_ids.has(str(inst.get("equipped_by", ""))):
			equip_bad.append({"instance_id": inst.get("instance_id", ""), "owner": inst.get("equipped_by", "")})
	var asc_origin_bad: Array = []
	for a in asc_list:
		if a.origin_world_id != "" and wm.get_world(a.origin_world_id) == null:
			asc_origin_bad.append({"ascended_id": a.ascended_id, "origin_world_id": a.origin_world_id})
	# 入侵缓存
	var defense_results: Dictionary = {}
	var battle_record_count: int = 0
	for cid in inv.get_campaign_ids_in_order():
		var camp: Dictionary = inv.get_campaign(cid)
		var dr = camp.get("defense_results", [])
		defense_results[str(cid)] = (dr as Array).size() if typeof(dr) == TYPE_ARRAY else -1
		battle_record_count += 1 if not (inv.get_battle_record(str(camp.get("last_battle_id", ""))).is_empty()) else 0
	report["state"] = {
		"mainline_completed": main.get_node("MainLineManager").get_completed_count(),
		"faith": gs.faith, "ascended_count": asc_list.size(),
		"connected_worlds": wm.get_connected_count(), "archived_worlds": archived_count,
		"dead_characters_retained_in_worlds": dead_char_count,
		"total_personal_history": total_personal_history, "total_important_memories": total_important,
		"duplicate_important_hosts": duplicate_important_hosts, "duplicate_event_worlds": duplicate_event_worlds,
		"worlds": worlds_summary,
		"ascended_ids": asc_ids.keys(), "formation_slots": formation_slots, "formation_invalid_refs": formation_bad,
		"ascended_origin_missing_world": asc_origin_bad,
		"equipment_instances": equip_instances.size(), "equipment_invalid_owner_refs": equip_bad,
		"invasion_defense_results": defense_results, "invasion_battle_records_present": battle_record_count,
		"invasion_records_cap": 10, "invasion_defense_results_cap": "none（不删除历史）",
		"arena_reports_before": asc.get_arena_reports().size(), "arena_reports_cap": 10,
		"world_battle_history_total": world_battle_history_total,
	}
	# 保存计时（同一状态重存）
	sm.save_path = OUT_SAVE_PATH
	var t1: int = Time.get_ticks_msec()
	var save_ok: bool = sm.save_game()
	var save_ms: int = Time.get_ticks_msec() - t1
	var out_bytes: int = -1
	var saved_text: String = ""
	if FileAccess.file_exists(OUT_SAVE_PATH):
		out_bytes = FileAccess.get_file_as_bytes(OUT_SAVE_PATH).size()
		saved_text = FileAccess.get_file_as_string(OUT_SAVE_PATH)
	report["save_same_state"] = {"ok": save_ok, "ms": save_ms, "bytes": out_bytes, "mem_mb": _mem_mb(), "peak_mb": _peak_mb()}
	report["save_security_scan"] = {
		"contains_api_key": saved_text.find("api_key") >= 0,
		"contains_OPENAI_API_KEY": saved_text.find("OPENAI_API_KEY") >= 0,
		"contains_sk_prefix": saved_text.find("sk-") >= 0,
		"contains_ai_service": saved_text.find("ai_service") >= 0,
	}
	# 演武场战报上限：再模拟 15 次
	var sims_ok: int = 0
	var t2: int = Time.get_ticks_msec()
	for i in range(15):
		var r: Dictionary = asc.simulate_arena_battle()
		if bool(r.get("ok", false)):
			sims_ok += 1
	var sim_ms: int = Time.get_ticks_msec() - t2
	report["arena_cap_test"] = {"ran_sims": 15, "ok": sims_ok, "ms": sim_ms, "reports_after": asc.get_arena_reports().size(), "cap_expected": 10}
	# 再存一次测量 10 份战报的体积变化
	var t3: int = Time.get_ticks_msec()
	sm.save_game()
	var save_ms2: int = Time.get_ticks_msec() - t3
	var out_bytes2: int = FileAccess.get_file_as_bytes(OUT_SAVE_PATH).size() if FileAccess.file_exists(OUT_SAVE_PATH) else -1
	report["save_after_arena"] = {"ms": save_ms2, "bytes": out_bytes2, "delta_bytes": out_bytes2 - out_bytes}
	# 清理副本
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(OUT_SAVE_PATH + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(OUT_SAVE_PATH + suffix))
		if FileAccess.file_exists(WORK_PATH + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(WORK_PATH + suffix))
	var f: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("[audit09 save] load_ok=%s load_ms=%d save_ms=%d bytes=%d->%d arena_reports=%d dup_important_hosts=%d dup_event_worlds=%d dead=%d" % [str(load_ok), load_ms, save_ms, copied, out_bytes, asc.get_arena_reports().size(), duplicate_important_hosts.size(), duplicate_event_worlds.size(), dead_char_count])
	quit(0)
