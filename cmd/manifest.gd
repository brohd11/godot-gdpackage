extends RefCounted
## Preloads the gdpackage command and its subcommands, so exporters that follow preloads include
## them and gdsh-manifest counts this as a command package. GDSh.Load skips this file; hosts find
## cmd/ through plugin_dirs (plugin install) or a command root (gdsh package install).

const GDPACKAGE = preload("res://addons/gdpackage/cmd/gdpackage/gdpackage.gd")

const NAMESPACES = [GDPACKAGE]

const COMMANDS = [
	GDPACKAGE,
	preload("res://addons/gdpackage/cmd/gdpackage/ci/ci.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/ci/release_workflow/release_workflow.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/ci/run_tests/run_tests.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/ci/test_workflow/test_workflow.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/export/export.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/init/init.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/init/license/license.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/init/package/package.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/init/plugin/plugin.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/install/install.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/min_version/generate_api/generate_api.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/min_version/min_version.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/new_plugin/new_plugin.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/open/export_dir/export_dir.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/open/gui/gui.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/open/open.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/require/check/check.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/require/consumers/consumers.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/require/require.gd"),
	preload("res://addons/gdpackage/cmd/gdpackage/require/update/update.gd"),
]
