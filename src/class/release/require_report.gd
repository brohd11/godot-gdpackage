@tool
extends RefCounted
## What a plugin's build requirements need to say: scans everything the plugin exports and maps
## each reference to the package it lands in - the nearest dir with a package cfg (PackageCfg) -
## so 50 files of one release come back as one package. Packages are grouped by the package making
## the reference, since that one's export_ignore/plugin_export.* is where `build_require` belongs.
## Its own graph keeps every dependent, so cross-package references cannot overwrite each other.

const UtilsLocal = preload("res://addons/gdpackage/src/class/utils_local.gd")
const UtilsRemote = preload("res://addons/gdpackage/src/class/utils_remote.gd")
const ExportFileUtils = UtilsLocal.ExportFileUtils
const ExportData = UtilsLocal.ExportData
const KeysData = ExportFileUtils.KeysData
const DependencyTags = UtilsLocal.DependencyTags
const DepScanner = UtilsRemote.DepScanner
const DepEdge = DepScanner.DepEdge
const DepResolver = preload("uid://dk5o25icemj48") #! resolve GDPackageInstall.DepResolver
const RequireUpdate = preload("res://addons/gdpackage/src/class/release/require_update.gd")
const MinVersionStamp = preload("res://addons/gdpackage/src/class/min_version/min_version_stamp.gd")

const CFG_NAMES = DepResolver.CFG_NAMES


## {target, plugin_name, config_path, groups: {from_package: {config, rows: [{dir, id, via, files,
## declared, refs}]}}, loose: {dir: files}, unused: {from_package: [id]}, errors}. `declared` is
## "build", "compile", "external" (in the config's `external` dirs, never a require) or "". `refs` is every reference behind the row, {from, line, kind, raw, to},
## sorted - `files` counts distinct targets, refs where each is made. A from_package of "" is a
## dependent outside any package. Top-level `files` is the crawl's roots and `external_dirs` the
## packages it left out, both for the minimum_engine_version stamp. other_transfers sources count
## as references from the target (kind "other_transfers"), since nothing else may reach them.
## Without an export config (a package that is never exported) every file in the package dir is
## a root instead, and `folder_scan` is true.
static func build(plugin_name:String) -> Dictionary:
	var report = {"target": "", "plugin_name": "", "config_path": "", "groups": {}, "loose": {},
		"unused": {}, "errors": [], "files": [], "external_dirs": [], "folder_scan": false}
	var package_dir = ExportFileUtils.ExportPaths.resolve_target(plugin_name)
	if package_dir == "":
		report.errors.append("Invalid package target (expected a path inside this project): " + plugin_name)
		return report
	var config_path = ExportFileUtils.get_export_config_path(plugin_name)
	report.plugin_name = package_dir
	report.config_path = config_path
	var cache = {}
	var target = _package_dir(package_dir.path_join("plugin.cfg"), cache)
	var roots = {}
	var external_dirs = {}
	var class_map = {}
	var exports = []
	if not FileAccess.file_exists(config_path):
		report.folder_scan = true
		for file in _folder_roots(package_dir, target, cache):
			roots[file] = true
		class_map = _global_class_map()
	else:
		var data = ExportData.new(config_path)
		if not data.data_valid:
			report.errors.append("the export crawl failed for %s:" % plugin_name)
			for entry in data.reporter.entries:
				if entry.level == UtilsLocal.Reporter.Level.ERROR:
					report.errors.append("  " + entry.text)
			return report
		exports = data.exports
		class_map = data.class_list
		for export in exports:
			for file:String in export.valid_files_for_transfer:
				roots[file] = true
			for dir in export.external_dirs:
				external_dirs[dir] = true

	report.target = target
	var needed = {target: {}} # from package -> {required package -> file count}
	var refs = {} # "from package|required package" -> [{from, line, kind, raw, to}]
	report.files = roots.keys()
	report.external_dirs = external_dirs.keys()
	var graph = _scan_files(roots.keys(), class_map)

	# Every edge, so a file referenced from inside and outside its package still counts the outside.
	var tally = {"target": target, "cache": cache, "needed": needed, "refs": refs, "counted": {}, "loose": report.loose}
	for edge in graph.edges:
		# a load() target compiles without the file - same rule as the export, it needs "#! gdp-dependency"
		if edge.to == "" or edge.kind == DepEdge.Kind.LOAD:
			continue
		var ref = {"from": edge.from, "line": edge.line_no, "kind": edge.kind_name(), "raw": edge.raw, "to": edge.to}
		_count_link(tally, edge.to, _package_dir(edge.from, cache), ref)
	# Transferred files may have no reference at all (e.g. a lib listed at runtime); the config is
	# their dependent. Each file counts, but refs list each row's `from` once, not every file.
	for export in exports:
		for entry in ExportFileUtils.get_other_transfer_data(export):
			var file:String = entry[KeysData.FROM]
			if not file.begins_with(KeysData.VIRTUAL):
				_count_link(tally, file, target, {})
		for row in export.other_transfers:
			var sources = row.get(KeysData.FROM)
			for source in (sources if sources is Array else [sources]):
				if source is String and not source.begins_with(KeysData.VIRTUAL):
					var package = _package_dir(source.trim_suffix("/").path_join("_"), cache)
					if package != target and package != "" and needed[target].has(package):
						var ref = {"from": config_path, "line": 0, "kind": "other_transfers", "raw": source, "to": source}
						var ref_key = "%s|%s" % [target, package]
						if not refs.has(ref_key):
							refs[ref_key] = []
						refs[ref_key].append(ref)

	var identities = {}
	for from in needed:
		var declared = _declared(from)
		var needed_ids = {}
		var rows = []
		for package in needed[from]:
			if not identities.has(package):
				identities[package] = package_identity(package)
			var identity = identities[package]
			needed_ids[identity.id] = true
			var state = "compile" if declared.compile.has(identity.id) else ("build" if declared.build.has(identity.id) else "")
			if _in_external(package, external_dirs):
				state = "external"
			var row_refs:Array = refs.get("%s|%s" % [from, package], [])
			row_refs.sort_custom(func(a, b): return a.from < b.from if a.from != b.from else a.line < b.line)
			rows.append({"dir": package, "id": identity.id, "via": identity.via, "files": needed[from][package],
				"declared": state, "refs": row_refs})
		rows.sort_custom(func(a, b): return a.id < b.id if a.id != b.id else a.dir < b.dir)
		report.groups[from] = {"config": declared.config, "rows": rows}
		# Only the target: this crawl reaches just part of any other package, so its declarations
		# can't be judged here. compile_require entries are expected not to be crawled at all.
		if from == target:
			var unused = declared.build.keys().filter(func(i): return not needed_ids.has(i))
			if not unused.is_empty():
				report.unused[from] = unused
	return report


## {id, via}: the git origin when the package dir is itself a checkout, else its cfg `url=` (a
## release package installed from a zip). Never the nearest .git further up - in this project that
## is the dev monorepo, which says nothing about where the package comes from.
static func package_identity(dir:String) -> Dictionary:
	var git = dir.path_join(".git")
	if DirAccess.dir_exists_absolute(git) or FileAccess.file_exists(git):
		var id = DepResolver.repo_id_from_url(DepResolver.origin_url(dir))
		if id != "":
			return {"id": id, "via": "git"}
	var from_url = DepResolver.repo_id_from_url(_cfg_value(dir, "url"))
	return {"id": from_url, "via": "url=" if from_url != "" else ""}


## `verbose` lists each row's references under it (RequireUpdate.ref_lines).
static func format(report:Dictionary, verbose:bool = false) -> String:
	var lines:Array[String] = []
	var froms = report.groups.keys()
	froms.sort()
	froms.erase(report.target)
	froms.push_front(report.target)

	for from in froms:
		var group = report.groups.get(from, {})
		var rows:Array = group.get("rows", [])
		if rows.is_empty():
			continue
		var header = from if from != "" else "(dependents outside any package)"
		if from != "" and not group.config:
			header += "  (no plugin_export config - it declares nothing)"
		lines.append(header)
		for r in rows:
			var name = r.id.trim_prefix("github.com/") if r.id != "" else "(no git origin or url=)"
			var state = "n/a"
			if r.declared == "external":
				state = "external"
				if r.id == "":
					name = r.dir
			elif from != "" and r.id != "":
				state = "declared (%s)" % r.declared if r.declared != "" else "MISSING"
			lines.append("    %-40s %-18s %3d file%s  %s%s" % [name, state, r.files, " " if r.files == 1 else "s",
				r.dir, "  [url=]" if r.via == "url=" else ""])
			if verbose:
				lines.append_array(RequireUpdate.ref_lines(r.get("refs", []), from, r.dir, "        "))

	if not report.loose.is_empty():
		lines.append("Files outside any %s package:" % "/".join(CFG_NAMES))
		var dirs = report.loose.keys()
		dirs.sort()
		for dir in dirs:
			lines.append("    %s  %d file%s" % [dir, report.loose[dir], "" if report.loose[dir] == 1 else "s"])

	if not report.unused.is_empty():
		lines.append("In build_require but not needed by the crawl:")
		for from in report.unused:
			for id in report.unused[from]:
				lines.append("    %s: %s" % [from, id.trim_prefix("github.com/")])

	if lines.is_empty():
		lines.append("Nothing outside %s is pulled in." % report.target)
	return "\n".join(lines)


## One reference from package `from` to file `to`: a requirement unless `to` is the target's own
## or in `from`'s package. A (file, from package) pair counts once; refs keep every occurrence
## (an empty ref is counted but not listed).
static func _count_link(tally:Dictionary, to:String, from:String, ref:Dictionary) -> void:
	var package = _package_dir(to, tally.cache)
	if package == tally.target and package != "":
		return # the plugin's own files are never a requirement
	if package == from and package != "":
		return
	if package != "" and not ref.is_empty():
		var ref_key = "%s|%s" % [from, package]
		if not tally.refs.has(ref_key):
			tally.refs[ref_key] = []
		tally.refs[ref_key].append(ref)
	var key = "%s|%s" % [to, from]
	if tally.counted.has(key):
		return
	tally.counted[key] = true
	if package == "":
		tally.loose[to.get_base_dir()] = tally.loose.get(to.get_base_dir(), 0) + 1
		return
	if not tally.needed.has(from):
		tally.needed[from] = {}
	tally.needed[from][package] = tally.needed[from].get(package, 0) + 1


## Every file a never-exported package holds: not under an export-ignore dir (tests, fixtures) or
## a nested package. GetFiles already skips dot dirs and .gdignore'd ones.
static func _folder_roots(package_dir:String, target:String, cache:Dictionary) -> Array:
	var roots = []
	var scan = UtilsRemote.GetFiles.open(package_dir)
	scan.ignore_dir_names = DepResolver.ExportIgnore.NAMES.duplicate()
	for file:String in scan.get_files():
		if file.get_extension() in ["uid", "import"]:
			continue
		if _package_dir(file, cache) == target:
			roots.append(file)
	return roots


## Whether package `dir` sits in one of the config's `external` dirs (trailing "/").
static func _in_external(dir:String, external_dirs:Dictionary) -> bool:
	var probe = dir.trim_suffix("/") + "/"
	for ext:String in external_dirs:
		if probe.begins_with(ext):
			return true
	return false


## Says the requirements come from the whole folder, not an export crawl; "" otherwise.
static func folder_scan_note(report:Dictionary) -> String:
	if not report.get("folder_scan", false):
		return ""
	return "note: %s has no export config, so every file in it was scanned" % report.plugin_name


## class name -> script path, as ExportData builds it.
static func _global_class_map() -> Dictionary:
	var out = {}
	for entry in ProjectSettings.get_global_class_list():
		out[String(entry.get("class"))] = entry.get("path")
	return out


## Nearest ancestor dir holding a package cfg; "" when none does.
static func _package_dir(path:String, cache:Dictionary) -> String:
	return MinVersionStamp.package_dir(path, cache)


static func _scan_files(roots:Array, class_map:Dictionary):
	var scanner = DepScanner.open_many(roots)
	scanner.class_map = class_map
	scanner.include_missing = false # a file not on disk can't be packaged
	scanner.follow_load = false
	scanner.ignore_line_tags = [DependencyTags.IGNORE]
	scanner.ignore_dir_names = DepResolver.ExportIgnore.NAMES.duplicate()
	scanner.add_tag_handler(DependencyTags.TAG, DependencyTags.dependency_dir())
	return scanner.get_graph()


## {config, build, compile}: whether the package has an export config, and the repo ids it lists
## under each key.
static func _declared(dir:String) -> Dictionary:
	var out = {"config": false, "build": {}, "compile": {}}
	if dir == "":
		return out
	for path in DepResolver.ExportIgnore.candidates(dir, DepResolver.CONFIG_NAMES):
		if not FileAccess.file_exists(path):
			continue
		out.config = true
		var parsed = DepResolver.requires_in_export_config(FileAccess.get_file_as_string(path), path.get_extension(), _cfg_text(dir))
		for req in parsed.requires:
			out["compile" if req.compile else "build"][req.dep.repo_id] = true
		break
	return out


static func _cfg_value(dir:String, key:String) -> String:
	return DepResolver.unquote(DepResolver.PackageCfg.section(_cfg_text(dir)).get(key, ""))


static func _cfg_text(dir:String) -> String:
	var path = DepResolver.PackageCfg.find(dir) if dir != "" else ""
	return FileAccess.get_file_as_string(path) if path != "" else ""
