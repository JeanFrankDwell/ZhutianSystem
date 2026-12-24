extends RefCounted
## 将真实的两名当事人、上次交手和性格写进战报。回放读快照，不重新抽剧情。
static var bank: Array = []

static func rows() -> Array:
	if bank.is_empty():
		bank = JSON.parse_string(FileAccess.get_file_as_string("res://data/encounter_scenes.json"))
	return bank

static func answer(c:CharacterInstance, fallback:String) -> String:
	match c.personality:
		"勤勉": return "这招我拆过上百遍。今天正好试一次。"
		"谨慎": return "且慢。先约好规矩，点到为止。"
		"好奇": return "你方才那个起手式，能再使一次吗？"
		"友善": return "好啊。打完别急着走，我还有话想请教。"
		"孤僻": return "这里只有你我，少说客套话。"
		"坚韧": return "摔倒了再站起来就是。请！"
	return fallback

static func compose(w:WorldInstance,h:CharacterInstance,o:CharacterInstance,index:int,plan:Dictionary) -> Dictionary:
	var row:Array = rows()[index]
	var first := str(row[2])
	var reply := str(row[3])
	var memory := ""
	for i in range(w.battle_history.size()-1,-1,-1):
		var past:Dictionary = w.battle_history[i]
		var result:Dictionary = past.get("final_result",{})
		if result.get("winner_id","")==h.character_id and result.get("loser_id","")==o.character_id:
			memory = "上次输给你之后，我把那几招拆了又拆。今天再试一次。"
			break
		if result.get("winner_id","")==o.character_id and result.get("loser_id","")==h.character_id:
			memory = "上回你吃了亏。这一次，还要走同样的路吗？"
			break
	var thought := answer(h,reply)
	if h.health < 52:
		thought = "伤还没好全。不能硬接，先探一探虚实。"
	elif h.realm < o.realm:
		thought = "差着境界，硬拼没有胜算。得逼对方先出招。"
	elif h.breakthrough_count>0 and index%3==1:
		thought = "踏入%s后，我还没好好试过这股灵力。" % StarConfig.get_realm_name(h.realm)
	var text := str(plan.get("dialogue","")).split("|",false)
	if text.size()==2 and plan.get("opponent","")==o.character_id:
		first = text[0].strip_edges().left(45)
		reply = text[1].strip_edges().left(45)
	var lines := [[-1,str(row[1])],[1,first]]
	if memory!="":
		lines.append([1,memory])
	if thought!=reply:
		lines.append([0,thought])
	lines.append([0,reply])
	var mid := answer(o,"看清楚了，这才是我的后手！")
	return {"title":row[0],"cast":[h.character_id,o.character_id],"names":[h.name,o.name],"day":w.world_time,"place":w.get_region_name(h.location_id),"lines":lines,"during":[mid,"破绽在这里！" if h.personality!="谨慎" else "先避开锋芒，等对方换气。"],"ends":[row[5],row[4]],"index":index}

static func ending(scene:Dictionary, result:Dictionary) -> Array:
	var lost := str(result.get("loser_id",""))
	var seat := (scene.cast as Array).find(lost)
	if seat<0 or result.get("outcome","") in ["draw","timeout"]:
		return [-1,"一声钟响，两人各自收势，约好改日再论高下。"]
	return [seat,scene.ends[seat]]

static func quiet_day(w:WorldInstance,h:CharacterInstance) -> void:
	var age:=w.world_time-h.system_bind_day
	if age<1 or (age-1)%8!=0:
		return
	var guests: Array=[]
	for other in w.get_alive_characters_in_region(h.location_id):
		if other!=h and not other.in_battle and not other.ascended and not other.demon_fallen:
			guests.append(other)
	if guests.is_empty(): return
	var o:CharacterInstance=guests[absi(hash([age,w.seed,h.character_id]))%guests.size()]
	var encounters: Array=[
		["借火","暮色将合。风把灯吹灭两次，第三次，有人抬手替你挡住了风。","你走得这么急，是去赴谁的约？","我也想知道，路的尽头究竟有谁在等。","不妨先坐坐。你瞧，天上第一颗星出来了。"],
		["纸上故乡","茶棚里，一张纸被摊在两人面前。上面只画了一条河。","我离家太久，竟想不起河那边是什么。","也许是一条你走过许多次，却从没回头看过的路。","等有朝一日回去，我要把它补完。"],
		["无人落子","路边有一盘残局，黑子捏在指间，迟迟没有落下。","明知这一子必输，你还会下吗？","若只挑稳赢的局，这一生也没几步可走。","那就请你替我落这一子吧。"],
		["风中铃","一只铜铃挂在低枝上，铃舌已经不见了。","听说把心愿说给它听，就没人能偷听。","若是说出口便能成真，谁还肯日夜苦修？","我倒觉得，能说出来就已经很好。"],
		["桥下灯","一盏河灯打着旋，被枯枝拦在水边。","你说，放灯的人知不知道它走不了多远？","送它一程吧。再远的路都得从眼前走起。","好。你扶住树枝，我来拨水。"],
		["檐前小雪","白絮落在掌心。不是雪，是从远方飘来的芦花。","你也把它当成雪了？","想起从前有人说，见第一场雪就回来。","既然还没落雪，那就还有盼头。"],
		["夜半药香","炉边的药罐咕嘟作响，草木的苦味漫过窗棂。","苦不苦？练功也不能拿身子开玩笑。","从前嫌苦，如今倒觉得这是平安的味道。","等你好些，我们再走一遭。"],
		["破境以后","几枚细石在你脚下微微震动。来人蹲下，轻轻一指按住其中一枚。","境界进了，心可跟上了？","我原以为登高便能望远，谁知山外还有山。","正好。往后又有值得走的路了。"]
	]
	var idx:=int((age-1)/8)%6
	if h.health<46: idx=6
	elif h.breakthrough_count>0 and age%24==17: idx=7
	var script:Array=encounters[idx]
	var talk: Array=[[-1,script[1]],[1,script[2]],[0,script[3]],[1,script[4]]]
	if h.personality=="孤僻": talk.insert(2,[-1,h.name+"沉默许久，才终于开口。"])
	elif h.personality=="友善": talk.insert(2,[-1,h.name+"侧过身，给对方让出半个座位。"])
	var key:="days_"+h.character_id
	if not w.world_flags.has(key): w.world_flags[key]=[]
	var book:Array=w.world_flags[key]
	book.append({"cast":[h.character_id,o.character_id],"names":[h.name,o.name],"place":w.get_region_name(h.location_id),"day":w.world_time,"title":script[0],"lines":talk})
	if book.size()>20: book.pop_front()
	var met_key:="met_"+h.character_id
	if not w.world_flags.has(met_key): w.world_flags[met_key]=[]
	if o.character_id not in w.world_flags[met_key]: w.world_flags[met_key].append(o.character_id)
	h.add_memory(w.world_time,"character_meeting","在%s与%s相遇，谈起「%s」。" % [w.get_region_name(h.location_id),o.name,script[0]],32)
