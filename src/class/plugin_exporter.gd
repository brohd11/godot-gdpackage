class_name GDPackage
## The editor-side API over the export lib. Nothing here reaches the GUI at load time, so commands
## that go through it stay usable without the plugin enabled.

const UtilsRemote = preload("res://addons/_lib/gdpackage/export/src/utils_remote.gd")
const UtilsLocal = preload("res://addons/_lib/gdpackage/export/src/utils_local.gd")
const PluginExporterStatic = UtilsLocal.PluginExporterStatic
const PluginInit = UtilsLocal.PluginInit
const PackageDiscovery = preload("res://addons/_lib/gdpackage/export/src/export/package_discovery.gd")
const ReleaseExport = preload("res://addons/_lib/gdpackage/export/src/release/release_export.gd")
const TestCI = preload("res://addons/_lib/gdpackage/export/src/release/test_ci.gd")
# Loaded on use, like the GUI: dialogs need the plugin's hub, which the gdsh build leaves out.
const PLUGIN_INIT_DIALOGS = "res://addons/gdpackage/src/class/plugin_init_dialogs.gd" #! gdp-ignore
const PLUGIN_SCRIPT = "res://addons/gdpackage/plugin.gd" #! gdp-ignore
## Old spelling of a pre/post script base; new scripts extend GDPackageExportScript.
const ExportScript = preload("res://addons/_lib/gdpackage/export/src/export/export_script.gd")

enum TargetAddons {
	ALL,
	VALID,
	NOT_VALID,
}

## `reporter` (UtilsLocal.Reporter) collects what the export says, e.g. for a console sink.
static func export(plugin_name:String, reporter = null):
	return PluginExporterStatic.export_by_name(plugin_name, reporter)

## Pinned export: deps resolved to tags, exported from a workspace of those tags, then compile
## checked. `refresh` re-checks cached tags against their remotes; `local` fetches from this
## project's checkouts instead, so tags needn't be pushed.
static func export_release(plugin_name:String, refresh:=false, local:=false, reporter = null, local_toolchain:=false) -> bool:
	return ReleaseExport.export_release(plugin_name, refresh, local, reporter, "", local_toolchain)

static func new_plugin(plugin_name:String):
	load(PLUGIN_INIT_DIALOGS).new_plugin(plugin_name)

static func plugin_init(plugin_name:String):
	load(PLUGIN_INIT_DIALOGS).plugin_init(plugin_name)

static func package_init(target:String, cfg_name:String = "package.cfg"):
	load(PLUGIN_INIT_DIALOGS).package_init(target, cfg_name)

static func add_release_workflow(target:String, allow_project_root:bool = false) -> String:
	return PluginInit.add_release_workflow(target, allow_project_root)

static func add_test_workflow(target:String, allow_project_root:bool = false) -> String:
	return PluginInit.add_test_workflow(target, allow_project_root)

## Test CI locally: the package's suites against its requires at their tags, in a workspace.
static func test_package(target:String, refresh:bool = false, local:bool = false, reporter = null, local_toolchain:bool = false) -> bool:
	return TestCI.test_package(target, refresh, local, "", reporter, local_toolchain)

static func gui_open(plugin_name:String):
	var export_file_path = UtilsLocal.ExportFileUtils.get_export_config_path(plugin_name)
	if not FileAccess.file_exists(export_file_path):
		printerr("File does not exist: %s" % export_file_path)
		return
	var plugin = load(PLUGIN_SCRIPT) # lazily: the GUI is only needed here
	if plugin == null or not is_instance_valid(plugin.instance):
		printerr("GDPackage instance not found. Make sure plugin is enabled.")
		return
	
	var dock_manager = plugin.instance.new_gui_instance()
	var gui_instance = dock_manager.get_plugin_control()
	
	var read_file = true
	gui_instance.load_export_file(export_file_path, read_file)

static func open_export_folder(plugin_name:String):
	var export_config_path = UtilsLocal.ExportFileUtils.get_export_config_path(plugin_name)
	if not FileAccess.file_exists(export_config_path):
		printerr("Could not find file: %s" % export_config_path)
		return
	PluginExporterStatic.open_export_dir(export_config_path)


static func get_addons_dirs(limit_to:=TargetAddons.VALID) -> Dictionary:
	return PackageDiscovery.discover("res://addons", limit_to)

static func get_unpackaged_dirs() -> Dictionary:
	return PackageDiscovery.discover_unpackaged("res://addons")
