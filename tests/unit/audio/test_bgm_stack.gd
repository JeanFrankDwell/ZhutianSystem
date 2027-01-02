extends "res://tests/helpers/test_case.gd"
## BGM 叠加层纯逻辑：基础曲、owner 置顶/替换、按层恢复与清空。

func test_set_base_sets_active_and_clears_layers() -> void:
	var stack = BgmStack.new()
	assert_true(stack.set_base("world"), "首次设置基础曲应生效")
	assert_eq(stack.get_active_track(), "world", "无叠加层时应播放基础曲")
	assert_true(stack.push("battle", &"battle"), "压入战斗曲应成功")
	assert_true(stack.set_base("title"), "切换基础曲应生效")
	assert_eq(stack.get_active_track(), "title", "切换后应播放新基础曲")
	assert_false(stack.pop(&"battle"), "切换基础曲应清空旧叠加层")
	assert_eq(stack.get_layers().size(), 0, "叠加层应为空")

func test_push_same_owner_replaces_and_moves_to_top() -> void:
	var stack = BgmStack.new()
	stack.set_base("world")
	stack.push("ascension", &"ascension")
	stack.push("battle", &"battle")
	stack.push("ascension", &"ascension")
	assert_eq(stack.get_active_track(), "ascension", "同 owner 再次压入应置顶")
	assert_true(stack.pop(&"ascension"), "弹出置顶飞升曲应成功")
	assert_eq(stack.get_active_track(), "battle", "应露出下层战斗曲")
	assert_true(stack.pop(&"battle"), "弹出战斗曲应成功")
	assert_eq(stack.get_active_track(), "world", "应恢复基础曲")

func test_pop_lower_layer_keeps_active_track() -> void:
	var stack = BgmStack.new()
	stack.set_base("world")
	stack.push("ascension", &"ascension")
	stack.push("battle", &"battle")
	assert_true(stack.pop(&"ascension"), "弹出下层飞升曲应成功")
	assert_eq(stack.get_active_track(), "battle", "弹出非顶层不应改变当前曲目")
	assert_false(stack.has_owner(&"ascension"), "下层 owner 应已移除")

func test_pop_missing_and_empty_owner() -> void:
	var stack = BgmStack.new()
	stack.set_base("world")
	assert_false(stack.pop(&"missing"), "不存在的 owner 应返回 false")
	assert_false(stack.push("battle", &""), "空 owner 不应压入")
	assert_false(stack.pop(&""), "空 owner 不应弹出")
	assert_eq(stack.get_active_track(), "world", "失败调用不应改变当前曲目")

func test_stop_all_clears_base_and_layers() -> void:
	var stack = BgmStack.new()
	stack.set_base("world")
	stack.push("battle", &"battle")
	stack.stop_all()
	assert_eq(stack.get_active_track(), "", "停止全部后当前曲目应为空")
	assert_eq(stack.get_base_track(), "", "停止全部后基础曲应为空")
	assert_false(stack.pop(&"battle"), "停止全部后不应保留叠加层")
