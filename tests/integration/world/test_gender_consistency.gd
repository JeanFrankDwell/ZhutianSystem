extends "res://tests/fixtures/bound_host.gd"

func test_romance_rejects_same_gender_at_all_entry_points() -> void:
	for gender in ["female", "male"]:
		host.gender = gender
		var key := "romance_" + host.character_id
		world.world_flags.erase(key)
		var others: Array = []
		for c in world.characters:
			if c != host:
				c.gender = gender
				if not c.is_competitor and c.alive:
					others.append(c)
		var friend: CharacterInstance = others[0]
		RelationshipManager.apply_directed_delta(world, host.character_id, friend.character_id, {"affection":100, "trust":100, "familiarity":100}, "", ["恋人"])
		assert_false(RelationshipManager.add_tag(world, friend.character_id, host.character_id, "恋人"))
		assert_false(RelationshipManager.has_tag(world, host.character_id, friend.character_id, "恋人"))
		assert_true(RelationshipManager.has_tag(world, host.character_id, friend.character_id, "朋友"))
		simulation._maybe_romance(world, host, 30)
		assert_false(world.world_flags.has(key))
		var partner: CharacterInstance = others[1]
		partner.gender = "male" if gender == "female" else "female"
		RelationshipManager.apply_directed_delta(world, host.character_id, partner.character_id, {"affection":50,"trust":40,"familiarity":40})
		simulation._maybe_romance(world, host, 31)
		assert_eq(world.world_flags[key].partner_id, partner.character_id)

func test_old_world_repairs_only_invalid_romance() -> void:
	var friend: CharacterInstance = world.characters[0] if world.characters[0] != host else world.characters[1]
	host.gender = "female"
	friend.gender = "female"
	for pair in [[host, friend], [friend, host]]:
		var a: CharacterInstance = pair[0]
		var b: CharacterInstance = pair[1]
		a.relations[b.character_id] = RelationshipManager.make_record(a.character_id,b.character_id,90,93,70,45,0,["朋友","恋人"])
		world.world_flags["romance_" + a.character_id] = {"partner_id":b.character_id,"stage":4,"day":1}
	var restored := WorldInstance.from_dict(world.to_dict())
	assert_false(restored.world_flags.has("romance_" + host.character_id))
	assert_false(restored.world_flags.has("romance_" + friend.character_id))
	assert_false(RelationshipManager.has_tag(restored,friend.character_id,host.character_id,"恋人"))
	var rec := RelationshipManager.get_record(restored,host.character_id,friend.character_id)
	assert_eq(rec.relationship_tags, ["朋友"])
	assert_eq(rec.affection,93)
	friend.gender = "male"
	restored = WorldInstance.from_dict(world.to_dict())
	assert_eq(restored.world_flags["romance_" + host.character_id].stage,4)
	assert_true(RelationshipManager.has_tag(restored,friend.character_id,host.character_id,"恋人"))

func test_portraits_match_profile_battle_replay_and_ascension() -> void:
	for gender in ["female","male"]:
		host.gender = gender
		host.name = "叶长风" if gender == "female" else "叶若雪"
		var spec := PortraitComposer.resolve_character(host,world)
		assert_true(PortraitComposer.matches_gender(spec,gender))
		var actor := CombatantState.from_character(host,world,0)
		var restored := CombatantState.from_dict(actor.to_dict())
		assert_eq(PortraitComposer.resolve_from_snapshot(restored.to_dict()),spec)
		assert_eq(PortraitComposer.snapshot_gender(restored.to_dict()),gender)
		var other := "male" if gender == "female" else "female"
		var stale := PortraitComposer.resolve_from_snapshot({"name":host.name,"gender":other})
		var snap := {"character_id":host.character_id,"name":host.name,"gender":gender,"portrait_spec":stale}
		assert_eq(PortraitComposer.resolve_from_snapshot(snap,world),spec)
		assert_true(PortraitComposer.matches_gender(PortraitComposer.resolve_from_snapshot(snap),gender))
		var asc := AscendedCharacter.from_dict(snap)
		assert_eq(asc.gender,gender)
		assert_true(PortraitComposer.matches_gender(asc.portrait_spec,gender))
		for school in CharacterInstance.COMBAT_SCHOOLS:
			for frame in 3:
				var tex := PortraitComposer.fighter_texture(school,gender,frame)
				assert_true(tex != null and tex.get_height() > 0)
				assert_true(tex != PortraitComposer.fighter_texture(school,other,frame))
	var legacy := CharacterInstance.from_dict({"character_id":"old","name":"叶长风","gender":"女"})
	assert_eq(legacy.gender_label(),"女")
	assert_eq(PortraitComposer.resolve_character(legacy).gender,"female")
