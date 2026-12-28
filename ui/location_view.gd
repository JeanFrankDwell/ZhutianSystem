extends Control
## 宿主所在地点的观察窗。只读取当前行动，切换景物不消耗世界时间。
signal map_requested

# 新发现的地点 ID 由地图坐标决定。旧档也保留了地名后缀，用它区分泉和峰、洞天和遗府。
const TRAILS := {"村":"village", "渡":"blackwater_crossing", "观":"sect_hall", "泉":"spring", "峰":"peak", "洞天":"secret_realm", "遗府":"ruins"}
const DETAILS := {
	"spring": ["泉眼", "一串细泡从石底冒出，吹开浮在水面的竹叶。", "水边", "苔痕间一线清流，顺着石缝钻进竹林。"],
	"peak": ["云海", "云浪掠过山脊，远峰像小舟一样浮了起来。", "松下", "风从崖下倒卷上来，松针落在了高枝上。"],
	"ruins": ["断壁", "月光斜照，墙上几道剑痕竟连成一式。", "庭前", "青藤穿过石砖，缠住半枚碎裂的门环。"],
	"sect_hall": ["山门铜钟", "钟声越过松梢，惊起一群白鹤。", "问道阶", "青石正中，足迹磨出了一道浅槽。"],
	"town": ["河埠", "乌篷船擦过石岸，红灯笼在水里晃了晃。", "临水铺子", "竹帘卷起一半，茶香混着炒栗子的甜味。"],
	"village": ["溪边", "柳梢轻点水面，惊散了树荫里的小鱼。", "田埂", "稻浪过处，草人的旧斗笠歪向一边。"],
	"cultivation_area": ["听瀑台", "水声忽远忽近，石台上凝着细密的露珠。", "雾中花", "花瓣沾了灵雾，脉络泛出浅浅的青光。"],
	"secret_realm": ["石门", "门内水光倒流，映出一轮残月。", "古阵", "石缝间的微光逐一点亮，又从尽头熄灭。"],
	"cangxuan_league": ["议事席", "长案两侧的座次，按各宗的印记排开。", "井册", "竹简边角起了毛，每一枚都刻着井号。"],
	"spirit_well_city": ["古井", "灵光穿过井沿，在砖墙上折出七色。", "井市", "摊贩把空瓷瓶排成一圈，等着接井水。"],
	"red_rock_territory": ["矿道", "岩层里夹着一道铜绿，沿崖壁斜斜向下。", "关隘", "红沙卷上旗面，遮住了半枚领主印。"],
	"blackwater_crossing": ["渡船", "缆绳一紧，船板便发出低低的吱呀声。", "水灯", "灯影被船桨划碎，转眼又聚成一团。"],
	"myriad_well_plain": ["井群", "隔着几里地，井底的回声竟能彼此应和。", "潮眼", "草叶齐齐伏向井口，碎石却浮在半空。"],
	"lighthouse_keep": ["塔顶", "灵焰每跳动一次，远山便亮起一道金边。", "守灯台", "石台积满灯油，凝成一层琥珀色的壳。"],
	"ash_town": ["街巷", "灰烬像雪一样落下来，沾到炭火就亮了。", "避难棚", "屋檐下挂着一串缺口的碗，洗得很干净。"],
	"chiyuan_rift": ["渊口", "赤光从地底涌上来，连影子都指向天空。", "断崖", "深处传来铁索碰撞声，风却早已停了。"],
	"blight_valley": ["枯林", "树皮下鼓起紫色的筋络，缓缓搏动。", "异草", "叶尖滴下的露水，在石面蚀出一串小孔。"],
	"ember_vein": ["火脉", "熔岩流过，黑色的岩壳裂成一片片金鳞。", "矿架", "木梁上缠着焦黑的铁箍，摸不得。"],
}

var _host: CharacterInstance
var _location := ""
var _art := ""
var _spot := 0
var _danger := false
var _portrait: Control
var _portrait_key := ""
var _texture: Texture2D
var _stage: ColorRect
var _stage_school := ""
var _title := ""
var _status := ""

func _ready() -> void:
	$Map.pressed.connect(func() -> void: map_requested.emit())
	$Inspect.pressed.connect(func() -> void:
		_spot = 1 - _spot
		queue_redraw()
	)

func _update_stage(host: CharacterInstance) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var school := host.combat_school if host.combat_school in ["sword", "body", "poison", "mage"] else "sword"
	if _stage != null and _stage.key == _art and _stage_school == school and _stage.gender == host.resolved_gender():
		return
	if _stage != null:
		remove_child(_stage)
		_stage.queue_free()
	_stage_school = school
	_stage = preload("res://assets/hd2d/location_stage.gd").new()
	_stage.key = _art
	_stage.school = school
	_stage.gender = host.resolved_gender()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.show_behind_parent = true
	add_child(_stage)
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.offset_bottom = -82

func observe(world: WorldInstance, host: CharacterInstance) -> bool:
	if host == null or not host.alive or not world.seen_region(host.location_id):
		return false
	var region := world.get_region(host.location_id)
	var id := str(region.get("region_id", ""))
	var art := id
	if id.begins_with("trail_"):
		for suffix in TRAILS:
			if str(region.name).ends_with(suffix):
				art = TRAILS[suffix]
				break
	if not DETAILS.has(art):
		return false
	if _host != host or id != _location or art != _art:
		_art = art
		_texture = PixelTheme.texture("locations/%s.png" % art)
		_location = id
		_spot = 0
	_update_stage(host)
	if _texture == null:
		return false
	var portrait_key := host.resolved_gender() + "/" + host.combat_school
	if _host != host or _portrait_key != portrait_key:
		_portrait_key = portrait_key
		if _portrait != null:
			_portrait.queue_free()
		_host = host
		_portrait = PortraitView.create_for_character(host, world, Vector2(54, 63))
		add_child(_portrait)
		_portrait.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_portrait.position = Vector2(12, size.y - 72)
		_portrait.size = Vector2(54, 63)
	var expedition := host.action_state in ["explore", "seek_treasure", "battle", "in_battle", "combat_patrol"]
	_danger = region.type == "secret_realm" or (region.type == "cultivation_area" and expedition)
	_title = str(region.name)
	var detail := "健康 %d / 100" % host.health if _danger else "修炼 +%d%%" % roundi(float(region.get("cultivation_bonus", 0)) * 100)
	var action := "抵达" if host.action_state == "move" else HostBehavior.get_action_name(host.action_state)
	_status = "%s（%s） · %s   ｜   %s" % [host.name, host.gender_label(), action, detail]
	$Inspect.text = "探查" if _danger else "细看"
	queue_redraw()
	return true

func _draw() -> void:
	if _texture == null:
		return
	var accent := Color("ff9a72") if _danger else PixelTheme.JADE
	var ink := Color("260f19ec") if _danger else Color("091d26ec")
	if _stage == null:
		draw_texture_rect(_texture, Rect2(Vector2.ZERO, Vector2(size.x, size.y - 82)), false)
	var font := get_theme_default_font()
	draw_rect(Rect2(10, 10, 220, 38), ink)
	draw_rect(Rect2(10, 10, 4, 38), accent)
	draw_string(font, Vector2(25, 35), "副本" if _danger else "生活", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, accent)
	draw_string(font, Vector2(76, 36), _title, HORIZONTAL_ALIGNMENT_LEFT, 148, 19, PixelTheme.PAPER)
	var y0 := size.y - 82
	draw_rect(Rect2(0, y0, size.x, 82), ink)
	draw_rect(Rect2(0, y0, size.x, 2), accent)
	draw_string(font, Vector2(78, y0 + 31), _status, HORIZONTAL_ALIGNMENT_LEFT, size.x - 163, 16, accent)
	var details: Array = DETAILS[_art]
	var line := "%s  ·  %s" % [details[_spot * 2], details[_spot * 2 + 1]]
	draw_string(font, Vector2(78, y0 + 61), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 162, 14, PixelTheme.PAPER)
