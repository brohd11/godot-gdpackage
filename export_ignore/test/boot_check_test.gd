@tool
extends EditorScript
## The release boot check enables the exported plugin and fails on errors it raises while running:
## a runtime load of a file left out, a missing dir (code_completions' first-run alias read), init
## deferred past the first frames, and _enable_plugin/_disable_plugin (a collection's sub-plugins).
## A clean plugin must pass, or headless editor noise would fail every release. Writes to ~ must
## land in the sandboxed home.

const CompileCheck = preload("res://addons/gdpackage/src/class/release/compile_check.gd")
const BootCheck = preload("res://addons/gdpackage/src/class/release/boot_check.gd")
const Runner = preload("res://addons/gdpackage/src/class/release/release_runner.gd")
const ROOT = "user://pe_boot_check_test"
const INSTALL = "res://addons/bc_fixture"
const MARKER = ".pe_boot_check_marker"

const CLEAN_PLUGIN = """@tool
extends EditorPlugin

func _enter_tree() -> void:
	var f = FileAccess.open(OS.get_environment("HOME").path_join("%s"), FileAccess.WRITE)
	f.store_string("boot")
	f.close()
"""

const BAD_PLUGIN = """@tool
extends EditorPlugin

func _enable_plugin() -> void:
	push_error("bc_marker_enable")

func _disable_plugin() -> void:
	push_error("bc_marker_disable")

func _enter_tree() -> void:
	DirAccess.get_files_at("res://bc_missing_dir")
	var missing = load("res://addons/bc_fixture/missing_now.gd")
	if missing == null:
		push_error("bc_marker_missing_now")
	_late()

func _late() -> void:
	await get_tree().create_timer(1.0).timeout
	push_error("bc_marker_late")
"""


static func run_tests() -> Dictionary:
	var root = ProjectSettings.globalize_path(ROOT)
	var failures:Array[String] = []
	Runner.remove_dir(root)

	var real_marker = OS.get_environment("HOME").path_join(MARKER)
	var marker_existed = FileAccess.file_exists(real_marker)
	var clean_work = root.path_join("work_clean")
	var errors = _boot(_fixture(root.path_join("clean"), CLEAN_PLUGIN), clean_work)
	if not errors.is_empty():
		failures.append("a clean plugin reported boot errors: %s" % [errors])
	if not FileAccess.file_exists(clean_work.path_join(BootCheck.HOME_DIR).path_join(MARKER)):
		failures.append("a write to HOME did not land in the sandboxed home")
	if not marker_existed and FileAccess.file_exists(real_marker):
		DirAccess.remove_absolute(real_marker)
		failures.append("a write to HOME reached the real home")

	errors = _boot(_fixture(root.path_join("bad"), BAD_PLUGIN), root.path_join("work_bad"))
	for expect in ["bc_missing_dir", "bc_marker_missing_now", "bc_marker_late", "bc_marker_enable", "bc_marker_disable"]:
		if not errors.any(func(e): return expect in e):
			failures.append("boot error '%s' wasn't reported: %s" % [expect, errors])

	var lib = root.path_join("lib")
	_write(lib.path_join("package.cfg"), '[package]\nname="bc_lib"\n')
	if not BootCheck.boot_errors(lib, INSTALL, root.path_join("work_lib"), "").is_empty():
		failures.append("a library without plugin.cfg was booted")

	Runner.remove_dir(root)
	var output:Array[String] = []
	if failures.is_empty():
		output.append("PASS  boot_check_test")
	else:
		output.append("FAIL  boot_check_test")
		for f in failures:
			output.append("  " + f)
	return {"result": failures.size(), "output": output}


## The release order: compile check first, its output as the boot baseline.
static func _boot(plugin_dir:String, work_dir:String) -> Array[String]:
	var compiled = CompileCheck.compile_run(plugin_dir, INSTALL, work_dir)
	if not compiled.errors.is_empty():
		return compiled.errors
	return BootCheck.boot_errors(plugin_dir, INSTALL, work_dir, compiled.output, 2.0)


static func _fixture(dir:String, plugin_text:String) -> String:
	_write(dir.path_join("plugin.cfg"), '[plugin]\nname="bc"\ndescription=""\nauthor=""\nversion="1.0"\nscript="plugin.gd"\n')
	_write(dir.path_join("plugin.gd"), plugin_text % MARKER if "%s" in plugin_text else plugin_text)
	return dir


static func _write(path:String, text:String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _run() -> void:
	var res = run_tests()
	print("\n".join(res.output))
