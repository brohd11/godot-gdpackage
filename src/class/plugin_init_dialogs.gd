@tool
extends RefCounted
## Editor entry points for scaffolding: dialogs where a choice is needed, output to the Output panel.
## Commands and headless callers use the export lib's PluginInit write_* funcs, which never prompt.

const UtilsRemote = preload("res://addons/gdpackage/src/class/utils_remote.gd")
const PluginInit = preload("res://addons/_lib/gdpackage/export/src/export/plugin_init.gd")
const Confirmation = UtilsRemote.Confirmation
const FilePicker = UtilsRemote.FilePicker

static func new_plugin(plugin_dir_name, create_export:=true):
	var notes:Array[String] = []
	var plugin_dir = PluginInit.write_new_plugin(plugin_dir_name, notes)
	_report("Created plugin", plugin_dir, notes)
	if plugin_dir != "" and create_export:
		await plugin_init(plugin_dir)

static func plugin_init(plugin_name:=""):
	var target = plugin_name
	if target == "":
		var dialog = FilePicker.Editor.dir()
		dialog.dialog.title = "Pick plugin folder..."
		var resp = await dialog.get_response()
		if resp.cancelled:
			return
		target = resp.payload
	var overwrite = false
	var plugin_dir = PluginInit.ExportPaths.resolve_target(target)
	if plugin_dir != "" and FileAccess.file_exists(PluginInit.export_config_path(plugin_dir)):
		# handled emits a Response; Cancel gives payload false (closing the dialog, cancelled).
		var resp = await Confirmation.new("Overwrite: %s?" % PluginInit.export_config_path(plugin_dir)).handled
		if resp.cancelled or not (resp.payload is bool and resp.payload):
			return
		overwrite = true
	var notes:Array[String] = []
	var path = PluginInit.write_plugin_init(target, notes, overwrite)
	_report("Plugin init complete", path, notes)
	return path

## Turns any folder into a library package: a package cfg (`cfg_name`, one of PackageCfg.NAMES),
## its own git repo, src/, then plugin_init.
static func package_init(target:String, cfg_name:String = "package.cfg"):
	var notes:Array[String] = []
	var package_dir = PluginInit.write_package_files(target, cfg_name, notes)
	_report("Package init complete", package_dir, notes)
	if package_dir != "":
		return await plugin_init(package_dir)

static func _report(done:String, path:String, notes:Array[String]) -> void:
	for note in notes:
		if path == "":
			printerr(note)
		else:
			push_warning(note)
	if path != "":
		print("%s: %s" % [done, path])
