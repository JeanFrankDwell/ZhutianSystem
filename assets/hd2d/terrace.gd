extends Node3D
var mats: Array[ShaderMaterial]=[]
var grain:Texture2D
var relief:Texture2D
var art:Texture2D
var lamppos:Vector3
var rng:=RandomNumberGenerator.new()

func surface(c:String, k:int)->ShaderMaterial:
	var m:=ShaderMaterial.new()
	m.shader=preload("res://assets/hd2d/shaders/masonry.gdshader")
	m.set_shader_parameter("grain",grain)
	m.set_shader_parameter("relief",relief)
	m.set_shader_parameter("sprite",art)
	m.set_shader_parameter("kind",k)
	var rgb:=Color(c)
	m.set_shader_parameter("tint",Vector3(rgb.r,rgb.g,rgb.b))
	m.set_shader_parameter("lamp",lamppos)
	if k<2: mats.append(m)
	return m

func piece(p:Vector3,s:Vector3,m:Material,rounds:=0)->MeshInstance3D:
	var obj:=MeshInstance3D.new()
	if rounds==0:
		obj.mesh=BoxMesh.new()
	else:
		var cy:=CylinderMesh.new()
		cy.radial_segments=rounds
		cy.rings=1
		cy.height=1.
		cy.top_radius=.36
		cy.bottom_radius=.5
		obj.mesh=cy
	obj.material_override=m
	add_child(obj)
	obj.position=p
	obj.scale=s
	return obj

func build(key:String,noise:Texture2D,normal:Texture2D,hero:Texture2D)->void:
	rng.seed=hash(key)
	grain=noise
	relief=normal
	art=hero
	var wet:=key in ["town","blackwater_crossing","village","spring","cultivation_area","secret_realm","spirit_well_city","myriad_well_plain"]
	var lava:=key in ["chiyuan_rift","ember_vein"]
	var wood:=key in ["town","blackwater_crossing","village","cangxuan_league","ash_town"]
	var wild:=key in ["peak","spring","cultivation_area","blight_valley","secret_realm","myriad_well_plain","ruins","chiyuan_rift","ember_vein","red_rock_territory"]
	lamppos=Vector3(rng.randf_range(3.1,4.35),0,.26)
	var floor_colors:=["726778","837883","686576","86818e","736d79"] if not wood else ["985f45","875141","a16c52","935848","7f4a3d"]
	if key in ["red_rock_territory","ash_town","ember_vein"]: floor_colors=["85524a","995646","96574c","8a5140"]
	if key in ["peak","spring","cultivation_area","sect_hall"]: floor_colors=["778484","849392","a5a697","828880"]
	var tiles: Array=[]
	for c in floor_colors: tiles.append(surface(c,1 if wood else 0))
	var dark:=surface("312434" if wood else "383343",2)
	var red:=surface("81392b" if wood else "67576a",2)
	var brass:=surface("ce8b42",2)
	var amber:=surface("ffc063",3)
	var leaves:=surface("44683c" if not lava else "842624",4)
	var tip:=surface("97a94e" if not lava else "db4621",4)
	if key=="blight_valley":
		leaves=surface("482962",4)
		tip=surface("b652ce",4)

	var rows:=7 if wood else 4
	var step:=1.52/rows
	piece(Vector3(0,-1.55,.92),Vector3(14,.27,1.54),dark)
	for j in rows:
		var x:float=-7.-rng.randf()
		while x<6.6:
			var w:=rng.randf_range(1.6,3.4) if wood else rng.randf_range(.54,1.12)
			var stone:=piece(Vector3(x+w*.5,-1.42+rng.randf_range(-.012,.012),.18+step*(j+.5)),Vector3(w-.016,.12,step-.012),tiles[rng.randi()%tiles.size()])
			x+=w
			stone.rotation.x=.33
			stone.position.y-=(stone.position.z-.93)*.35
	for obj in get_children():
		if obj is MeshInstance3D and obj.material_override==dark:
			obj.rotation.x=.33
			obj.position.y-=.035
	var eaves:=surface("29273c",2)
	var silk:=surface("963029" if key!="cangxuan_league" else "34476c",2)
	var blossom:=surface("e4a44a" if key not in ["spring","village","sect_hall"] else "e79498",4)
	for sign_x in [-1,1]:
		if key in ["sect_hall","cangxuan_league","spirit_well_city","lighthouse_keep","ruins","red_rock_territory"]:
			var edge:float=sign_x*4.76
			var level:=rng.randf_range(.0,1.1) if key in ["ruins","red_rock_territory"] else 2.52
			piece(Vector3(edge,-1.03,.67),Vector3(.94,.57,.86),dark,8)
			for j in 3:
				piece(Vector3(edge,-.83+.08*j,.67),Vector3(.91-j*.10,.07,.92-j*.11),brass if j==1 else red,8)
			piece(Vector3(edge,(level-.68)/2,.67),Vector3(.56,level+.71,.56),silk if level>2. else dark,8)
			piece(Vector3(edge,level,.67),Vector3(.8,.15,.8),brass,8)
			if level>2.:
				piece(Vector3(edge-.52*sign_x,level-.1,.71),Vector3(1.64,.19,.46),eaves)
				piece(Vector3(edge-.68*sign_x,level-1.05,.71),Vector3(.37,1.9,.04),silk)
				for j in 2:
					piece(Vector3(edge-.68*sign_x,level-1.88+.08*j,.71),Vector3(.38,.025,.05),brass)
		if key in ["ash_town","blackwater_crossing","ember_vein","village","red_rock_territory"]:
			for i in 3:
				var u:float=sign_x*(4.32+i*.45)
				piece(Vector3(u,-1.07,.64),Vector3(.46,.67,.48),tiles[i],9)
				for j in 3: piece(Vector3(u,-1.3+.245*j,.64),Vector3(.49-j*.048,.047,.5-j*.048),dark,9)
		if wet and not lava:
			piece(Vector3(sign_x*4.08,-1.89,1.82),Vector3(3.9,.55,.65),dark,7)

		var x:float=sign_x*lamppos.x
		if not wild:
			for i in 8:
				var px:float=sign_x*(.93+i*.77)
				piece(Vector3(px,-.85,.23),Vector3(.092,.56,.09),red)
				piece(Vector3(px,-.555,.23),Vector3(.13,.07,.13),brass,6)
				piece(Vector3(px,-.635,.23),Vector3(.76,.065,.075),dark)
				piece(Vector3(px,-.92,.23),Vector3(.77,.048,.065),red)
				piece(Vector3(px,-1.018,.23),Vector3(.77,.065,.095),dark)
		var h:=rng.randf_range(.58,1.12) if not wild else rng.randf_range(-.58,-.19)
		piece(Vector3(x,-.98,.27),Vector3(.48,.28,.46),dark)
		piece(Vector3(x,(h-1.13)/2,.27),Vector3(.13,h+1.13,.13),red)
		piece(Vector3(x,h-.16,.27),Vector3(.18,.058,.19),brass)
		piece(Vector3(x,h,.27),Vector3(.52,.075,.52),dark)
		piece(Vector3(x,h+.225,.27),Vector3(.36,.38,.36),amber,8)
		for k in 4:
			var a:=k*PI*.5+PI*.25
			piece(Vector3(x+cos(a)*.187,h+.22,.27+sin(a)*.187),Vector3(.026,.38,.026),dark)
		for k in 4:
			piece(Vector3(x,h+.43+k*.057,.27),Vector3(.72-k*.14,.068,.72-k*.14),dark,4).rotation.y=PI*.25
		piece(Vector3(x,h+.68,.27),Vector3(.095,.105,.095),brass,6)
		for i in (40 if wild else 17):
			var px:float=sign_x*rng.randf_range(2.15 if wild else 3.78,5.85)
			var z:=rng.randf_range(1.04,1.78)
			var y:float=-1.48-(z-.93)*.26+rng.randf_range(-.08,.07)
			var r:=rng.randf_range(.14,.55)
			piece(Vector3(px,y,z),Vector3(r,r*.76,r),tiles[i%tiles.size()],6).rotation.z=rng.randf_range(-.33,.33)
			piece(Vector3(px,y+r*.32,z),Vector3(r*.81,r*.28,r*.8),leaves,5)
			var blade:=piece(Vector3(px,y+r*.58,z),Vector3(.07,r*.52,.08),tip if i%3==0 else leaves,4)
			if not lava and i%4==0: piece(Vector3(px,y+r*.8,z),Vector3(.08,.061,.08),blossom,5)
			blade.rotation.z=rng.randf_range(-.8,.8)
		if not lava and key not in ["cangxuan_league","ash_town","red_rock_territory"]:
			for i in 95:
				var r:=rng.randf_range(.07,.45)
				var px:=rng.randf_range(2.34,4.9)
				var y:=2.54-(px-2.2)*.42+rng.randf_range(-.37,.38)
				var leaf:=piece(Vector3(px*sign_x,y,2.36+rng.randf_range(-.33,.3)),Vector3(r*1.6,r*.77,r),(blossom if i%8==0 and key in ["village","sect_hall","spring","town"] else (leaves if i%5 else tip)),6)
				leaf.rotation.z=rng.randf_range(-.53,.53)
	if wet or lava:
		var water:=ShaderMaterial.new()
		water.shader=preload("res://assets/hd2d/shaders/river.gdshader")
		water.set_shader_parameter("grain",grain)
		if lava: water.set_shader_parameter("dye",Vector3(1.,.15,.01))
		piece(Vector3(0,-1.97,2.86),Vector3(16,.03,3.1),water).rotation.x=.10
	else:
		for i in 4:
			for j in 18:
				piece(Vector3((j-8.5)*.73,-1.78-.135*i,1.92+i*.38),Vector3(.717,.24,.37),tiles[rng.randi()%tiles.size()])
func update_actor(x:float,d:float)->void:
	for m in mats:
		m.set_shader_parameter("walk",x)
		m.set_shader_parameter("face",d)
