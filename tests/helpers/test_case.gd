extends RefCounted
## 每个 test_* 方法使用独立实例。钩子和用例均可 await。

var tree: SceneTree
var failures: Array[String] = []
var assertions: int = 0

func before_each() -> void:
	pass

func after_each() -> void:
	pass

func assert_true(value: bool, message: String = "") -> void:
	assert_eq(value, true, message)

func assert_false(value: bool, message: String = "") -> void:
	assert_eq(value, false, message)

func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	assertions += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		var prefix := "" if message.is_empty() else message + " — "
		failures.append("%s期望 %s，实际 %s" % [prefix, var_to_str(expected), var_to_str(actual)])
