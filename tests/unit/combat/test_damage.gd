extends "res://tests/helpers/test_case.gd"

func test_lethal_poison_triggers_retreat_only_once() -> void:
	var fighter := CombatantState.new()
	fighter.max_hp = 20
	fighter.current_hp = 20
	fighter.life_guard_active = true
	var hit := DamageResolver.apply_dot(fighter, 30.0, "attacker", "poison", 1.0, 20)
	assert_true(hit.life_guard_triggered, "致命毒伤应触发护命")
	assert_eq(fighter.current_hp, 1)
	assert_true(fighter.escaped, "护命后应撤离")

	var next_hit := DamageResolver.apply_dot(fighter, 30.0, "attacker", "poison", 2.0, 40)
	assert_false(next_hit.life_guard_triggered, "撤离后不能再次触发护命")
	assert_eq(fighter.current_hp, 1)
