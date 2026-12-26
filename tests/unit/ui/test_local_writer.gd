extends "res://tests/helpers/test_case.gd"

const Writer := preload("res://scripts/ui/local_scene_writer.gd")

func test_rewrite_starts_with_requested_second_character() -> void:
	assert_eq(Writer.parse("甲：我且问你。\n乙：请说。"), [])
	assert_eq(Writer.parse("乙：请说。\n甲：山下可好？"), [[1, "请说。"], [0, "山下可好？"]])
