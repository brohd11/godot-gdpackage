extends "res://addons/_lib/gdsh/src/core/command_base.gd" #! gdp-ignore

const RequireReport = preload("res://addons/_lib/gdpackage/export/src/release/require_report.gd")
const RequireUpdate = preload("res://addons/_lib/gdpackage/export/src/release/require_update.gd")
const RequireCheck = preload("res://addons/_lib/gdpackage/export/src/release/require_check.gd")
const PECommandUtils = preload("res://addons/gdpackage/src/class/command_utils.gd")

const _HELP = \
"List the packages a plugin's export pulls in, as its own require list: one require@tag per line,
the tag being each package's cfg version=. Runs the export crawl only.
  --tags     check the requires it declares (cfg require, compile_require, test_require) can be
             fetched and resolved as a build would; warn when a declaration understates a dependency's
             minimum. Missing tags, invalid packages and incompatible dependency graphs fail here
  --all      the full walk: every package referenced, grouped by the package whose require list it
             belongs in, marked declared or MISSING
  --verbose  with the list or --all: every reference behind each package, as file:line, kind,
             the text as written and the file it lands on
Usage: gdpackage require check [--tags] [--all] [--verbose] <plugin_name>"

var tags_flag := false
var all_flag := false
var verbose_flag := false

static func get_command_name() -> String:
	return "check"

static func get_self_command_data() -> Dictionary:
	return _command_data({
		&"help": _HELP + PECommandUtils.TARGET_HELP,
		&"positional_count": 1
	})

func _get_flags() -> Dictionary:
	var options = Options.new()
	options.add_option("--tags", {&"help": "Resolve declared requires at their tags and warn about understated requirements."})
	options.add_option("--all", {&"help": "Walk every dependency, grouped, with MISSING markers."})
	options.add_option("--verbose", {&"help": "List where each package is referenced (file:line)."})
	return options.get_options()

func _get_completions(ctx:Completion):
	if _completion_last_is_flag(ctx):
		return _get_completion_std_w_context(ctx, false)
	return PECommandUtils.plugin_name_completion(self, ctx, PECommandUtils.TargetAddons.VALID)

func _execute(ctx:Context):
	var sections:Array[String] = []
	var unresolved:Array = []
	if all_flag or not tags_flag:
		var report = RequireReport.build(positional_args[0])
		if not report.errors.is_empty():
			for e in report.errors:
				ctx.append_error(e)
			return ExitCode.FAIL
		# stderr: stdout stays one spec per line for piping.
		if report.folder_scan:
			ctx.append_error(RequireReport.folder_scan_note(report))
		sections.append(RequireReport.format(report, verbose_flag) if all_flag else "\n".join(RequireUpdate.self_list(report, verbose_flag)))
		# Rows update can't pin would vanish from the list; say why. Unversioned ones fail update,
		# unnamed ones (no git origin, no url=) it only skips.
		if not all_flag:
			var resolved = RequireUpdate.resolve_target(report)
			unresolved = resolved.errors
			for e in unresolved:
				ctx.append_error(e)
			for dir in resolved.unidentified:
				ctx.append_error("warning: %s has no git origin and no url= in its cfg, so it can't be listed" % dir)
	if not tags_flag:
		ctx.append_output("\n\n".join(sections))
		return ExitCode.FAIL if not unresolved.is_empty() else ExitCode.OK

	var result = RequireCheck.check_tags(_package_dir(positional_args[0]))
	sections.append(RequireCheck.format(result))
	ctx.append_output("\n\n".join(sections))
	for e in result.errors:
		ctx.append_error(e)
	if not unresolved.is_empty() or not result.errors.is_empty() or result.rows.any(func(r): return not r.ok):
		return ExitCode.FAIL
	return ExitCode.OK

static func _package_dir(target:String) -> String:
	return RequireReport.ExportFileUtils.ExportPaths.resolve_target(target)
