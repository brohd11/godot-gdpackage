@tool
extends RefCounted
## Runs a release export the way a user installs it: after CompileCheck has loaded every file, the
## same project is reopened and the probe enables the plugin (so _enable_plugin runs, as when ticked
## in Project Settings), leaves it running, then disables it. Unrewritten paths, files left out and
## failing init only show up here. HOME is sandboxed: first-run writes to ~ start clean and stay put.

const ReleaseRunner = preload("res://addons/gdpackage/src/class/release/release_runner.gd")

const PROBE_DIR = "pe_boot_probe"
const HOME_DIR = "home"
const DEFAULT_SECONDS = 3.0
const _GRACE_MSEC = 60000 # past the wait: a scan that never settles must not hang the release

const _PROBE = """@tool
extends EditorPlugin
# Written by GDPackage's release boot check: enables the exported plugin, lets it run, disables it.

var _deadline := 0

func _enter_tree() -> void:
	_deadline = Time.get_ticks_msec() + %d
	set_process(true)
	_run.call_deferred()

# Quitting without the result line is reported by the parent as an unfinished boot.
func _process(_delta:float) -> void:
	if Time.get_ticks_msec() > _deadline:
		get_tree().quit(3)

func _run() -> void:
	var fs = EditorInterface.get_resource_filesystem()
	await get_tree().process_frame
	while fs.is_scanning():
		await get_tree().process_frame
	EditorInterface.set_plugin_enabled("%s", true)
	await get_tree().create_timer(%s).timeout
	EditorInterface.set_plugin_enabled("%s", false)
	for i in 10:
		await get_tree().process_frame
	print("%s{}")
	get_tree().quit()
"""


## Errors the exported plugin raises while booting in `work_dir`, a project CompileCheck.compile_run
## already installed and imported. `baseline_output` is that run's output: its lines are the bare
## editor's own noise and are not counted. A plugin without plugin.cfg (a library) has nothing to boot.
static func boot_errors(plugin_dir:String, install_path:String, work_dir:String, baseline_output:String, seconds:float = DEFAULT_SECONDS) -> Array[String]:
	install_path = install_path.trim_suffix("/")
	var errors:Array[String] = []
	if not FileAccess.file_exists(plugin_dir.path_join("plugin.cfg")):
		return errors

	var total_msec = int(seconds * 1000) + _GRACE_MSEC
	var cfg = install_path.path_join("plugin.cfg")
	ReleaseRunner.write_plugin(work_dir, PROBE_DIR, _PROBE % [total_msec, cfg, seconds, cfg, ReleaseRunner.RESULT_PREFIX])
	var project = ReleaseRunner.project_godot("PE Boot Check", ["res://addons/%s/plugin.cfg" % PROBE_DIR])
	var file = FileAccess.open(work_dir.path_join("project.godot"), FileAccess.WRITE)
	if file == null:
		errors.append("could not write project.godot in " + work_dir)
		return errors
	file.store_string(project)
	file.close()

	# inside work_dir so it goes with it; .gdignore keeps the editor from scanning its own settings
	var home = work_dir.path_join(HOME_DIR)
	DirAccess.make_dir_recursive_absolute(home)
	FileAccess.open(home.path_join(".gdignore"), FileAccess.WRITE).close()
	var run = ReleaseRunner.godot(work_dir, ["--editor"], {"HOME": home, "USERPROFILE": home})

	var output:String = run.output
	var done_at = output.find(ReleaseRunner.RESULT_PREFIX)
	if done_at == -1:
		errors.append("plugin boot never finished (exit %d)" % run.exit)
	else: # what follows is shutdown: leak reports at exit are not boot errors
		output = output.substr(0, done_at)
	var baseline = ReleaseRunner.runtime_lines(baseline_output)
	for line in ReleaseRunner.runtime_lines(output):
		if line in baseline or "res://addons/%s/" % PROBE_DIR in line:
			continue
		errors.append(line)
	return errors
