@tool
extends EditorScript

## The plugin's side of rules the export lib tests on its own: the ci commands stay discoverable
## production code, the context menu's PLUGIN_EXPORTED literal survives a self-export, and the
## dependency view honours gdp-ignore like require does (editor only).
##
##     load("res://addons/gdpackage/export_ignore/test/plugin_wiring_test.gd").run_tests()

const TestFiles = preload("res://addons/_lib/gdpackage/export/src/export/test_files.gd")
const ParseGd = preload("res://addons/_lib/gdpackage/export/src/export/parse/parse_gd.gd")
const CommandLoader = preload("uid://c8so1oy2s8c5o") #! resolve GDSh.Load
const CONTEXT_MENUS = "res://addons/gdpackage/src/editor_plugins/plugin_exporter_context_menus.gd"
const DIR = "user://gdpackage_plugin_wiring_test/"

static var _failures:Array[String] = []
static var _passed:int = 0


static func run_tests() -> Dictionary:
	_failures = []
	_passed = 0
	_test_ci_commands()
	_test_self_export_flag()
	if Engine.is_editor_hint():
		_test_dep_view()
	var output:Array = ["plugin_wiring: %d passed, %d failed" % [_passed, _failures.size()]]
	output.append_array(_failures)
	return {"result": _failures.size(), "output": output}


func _run() -> void:
	print("\n".join(run_tests().output))


static func _test_ci_commands() -> void:
	var commands = CommandLoader.load_directory("res://addons/gdpackage/cmd/gdpackage/ci", true)
	_check("run_test command remains discoverable", commands.has("run_test"), true)
	if commands.has("run_test"):
		var script = commands.run_test[CommandLoader.Types.ScopeDataKeys.SCRIPT]
		_check("production run_test command is not excluded", TestFiles.new().is_test(script.resource_path), false)


# The menu inserts the declaration as a string; a flip matching literals would rewrite it.
static func _test_self_export_flag() -> void:
	var parser = ParseGd.new()
	var changed = []
	for line in FileAccess.get_file_as_string(CONTEXT_MENUS).split("\n"):
		if parser.post_export_edit_line(line) != line:
			changed.append(line.strip_edges())
	_check("self-export leaves the context menu literal", changed, [])


static func _test_dep_view() -> void:
	var leaf = _w("external/consumer_leaf.gd", "extends RefCounted\n")
	var root = _w("plugin/consumer.gd", 'const Leaf = preload("%s") #! gdp-ignore\n' % leaf)
	var view = load("res://addons/gdpackage/src/gui/panels/dep_view.gd").new()
	Engine.get_main_loop().root.add_child(view)
	view.set_current_file(root)
	_check("dependency view ignores tagged edge", view.dep_graph.get_dep_graph().has(leaf), false)
	_w("plugin/consumer.gd", 'const Leaf = preload("%s") #! gdp-ignore\nconst Other = preload("%s")\n' % [leaf, leaf])
	view.set_current_file(root)
	_check("dependency view retains other reference", view.dep_graph.get_dep_graph().has(leaf), true)
	view.queue_free()
	for f in ["external/consumer_leaf.gd", "plugin/consumer.gd"]:
		DirAccess.remove_absolute(DIR + f)


static func _w(relative:String, text:String) -> String:
	var path = DIR + relative
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


static func _check(label:String, actual, expected) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("  FAIL  %s (expected %s, got %s)" % [label, expected, actual])
