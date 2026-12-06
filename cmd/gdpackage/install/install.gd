extends "res://addons/_lib/gdsh/src/core/command_base.gd" #! gdp-ignore

const Installer = preload("uid://bcpq1kq0r03cn") #! resolve GDPackageInstall.Installer

const _HELP = \
"Install a package into this project from a require spec, placed where gdaddon would place it.
Records the install in the project's addon_manifest.yml when there is one, so gdaddon can update it.
  <spec>         [host/]owner/repo[/release][@tag[:glob]]; no tag (or @latest) takes the newest
                 stable release, else the newest stable tag. owner/repo/clone[@branch] installs a
                 git checkout, updated with git afterwards
  --require      also install the requirements its cfg declares, resolved as a build resolves them;
                 a newer copy already in the project is kept
  --no-manifest  don't record the install in addon_manifest.yml
  --force        reinstall when that version is already installed
Usage: gdpackage install [--require] [--no-manifest] [--force] <spec>"

var require_flag := false
var no_manifest_flag := false
var force_flag := false

static func get_command_name() -> String:
	return "install"

static func get_self_command_data() -> Dictionary:
	return _command_data({
		&"help": _HELP,
		&"positional_count": 1
	})

func _get_flags() -> Dictionary:
	var options = Options.new()
	options.add_option("--require", {&"help": "Also install the declared requirements."})
	options.add_option("--no-manifest", {&"help": "Don't record the install in addon_manifest.yml."})
	options.add_option("--force", {&"help": "Reinstall a version that is already installed."})
	return options.get_options()

func _execute(ctx:Context):
	var res = Installer.new().install(positional_args[0], {
		"require": require_flag, "manifest": not no_manifest_flag, "force": force_flag})
	var lines:Array[String] = []
	for i in res.installed:
		lines.append("installed %s %s -> %s" % [i.repo_id, i.tag, i.path])
	for line in res.skipped + res.notes:
		lines.append(line)
	if not lines.is_empty():
		ctx.append_output("\n".join(lines))
	for w in res.warnings:
		ctx.append_error("warning: " + w)
	for e in res.errors:
		ctx.append_error(e)
	if Engine.is_editor_hint() and not res.installed.is_empty():
		EditorInterface.get_resource_filesystem().scan()
	return ExitCode.FAIL if not res.errors.is_empty() else ExitCode.OK
