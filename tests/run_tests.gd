extends SceneTree
## --script res://tests/run_tests.gd [-- 目录或文件[::test_方法名]]
## 只在 unit 和 integration 目录下发现用例，不执行旧版 SceneTree 入口和审查脚本。

const TestCase := preload("res://tests/helpers/test_case.gd")
const BASE := "res://tests/"

# Godot 的运行时脚本错误可能只中断当前函数，不能让之前成功的断言掩盖错误。
class ErrorMonitor extends Logger:
	var count: int = 0

	func _log_error(_function: String, _file: String, _line: int, _code: String,
			_rationale: String, _editor_notify: bool, error_type: int,
			_script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			count += 1

var _errors := ErrorMonitor.new()
var _passed: int = 0
var _failed: int = 0

func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()

func _discover(folder: String, paths: Array[String]) -> void:
	for file in DirAccess.get_files_at(BASE + folder):
		if file.begins_with("test_") and file.ends_with(".gd"):
			paths.append(folder.path_join(file))
	for subdir in DirAccess.get_directories_at(BASE + folder):
		_discover(folder.path_join(subdir), paths)

func _run() -> void:
	var started := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var selector := args[0] if not args.is_empty() else ""
	var parts := selector.split("::")
	if args.size() > 1 or parts.size() > 2 or (parts.size() == 2 and not parts[1].begins_with("test_")):
		printerr("用法：-- integration/world/test_advice.gd::test_方法名")
		_finish(2)
		return
	var target := parts[0].trim_suffix("/")
	var paths: Array[String] = []
	for folder in ["unit", "integration"]:
		_discover(folder, paths)
	paths.sort()
	for path in paths:
		if target != "" and path != target and not path.begins_with(target + "/"):
			continue
		await _run_file(path, parts[1] if parts.size() == 2 else "")
	if _passed + _failed == 0:
		printerr("未匹配任何测试：", selector)
		_finish(2)
		return
	print("TDD 通过 %d，失败 %d，引擎错误 %d，耗时 %d ms" % [
		_passed, _failed, _errors.count, Time.get_ticks_msec() - started])
	_finish(1 if _failed > 0 or _errors.count > 0 else 0)

func _run_file(path: String, selected: String) -> void:
	var script := load(BASE + path) as GDScript
	if not script or not script.can_instantiate():
		printerr("[FAIL] 无法加载 ", path)
		_failed += 1
		return
	var base := script.get_base_script()
	while base != null and base != TestCase:
		base = base.get_base_script()
	if base == null:
		printerr("[FAIL] 用例须继承 tests/helpers/test_case.gd：", path)
		_failed += 1
		return
	var cases: Array[String] = []
	for method in script.get_script_method_list():
		var name := str(method.name)
		if name.begins_with("test_"):
			cases.append(name)
	if cases.is_empty():
		printerr("[FAIL] 未定义 test_* 方法：", path)
		_failed += 1
		return
	cases.sort()
	for name in cases:
		if selected == "" or selected == name:
			await _run_case(script, name, path + "::" + name)

func _run_case(script: GDScript, method: String, label: String) -> void:
	var started := Time.get_ticks_msec()
	var previous := _errors.count
	var test: TestCase = script.new()
	test.tree = self
	await test.before_each()
	if test.failures.is_empty() and _errors.count == previous:
		var before := test.assertions
		await test.call(method)
		if test.assertions == before:
			test.failures.append("测试方法未执行断言")
	await test.after_each()
	if _errors.count > previous:
		test.failures.append("出现引擎或脚本错误，详见上方日志")
	var ok := test.failures.is_empty()
	print("[PASS] " if ok else "[FAIL] ", label, " (", Time.get_ticks_msec() - started, " ms)")
	if ok:
		_passed += 1
	else:
		_failed += 1
		for reason in test.failures:
			printerr("  ", reason)

func _finish(code: int) -> void:
	OS.remove_logger(_errors)
	quit(code)
