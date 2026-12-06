@tool
extends RefCounted
## Resolves export config `external:` entries: packages a release references but never bundles.
## A res:// entry names a dir as-is. Anything else is a require spec, matched to a local package by
## the release workspace's install map, then its cfg url=, then a checkout's git origin. A
## `{dir, url}` entry names both, for a vendored addon with no identity of its own. Specs also
## go into the released cfg's require, and DepResolver installs them for build and compile.

const DepResolver = preload("uid://dk5o25icemj48") #! resolve GDPackageInstall.DepResolver
const PackageDiscovery = preload("res://addons/gdpackage/src/class/export/package_discovery.gd")
const PackageCfg = preload("uid://ddo8w07hts45v") #! resolve GDPackageSpec.Cfg
const ReleaseRunner = preload("res://addons/gdpackage/src/class/release/release_runner.gd")

## Written by ReleaseWorkspace from the lock; absent in the dev project.
const INSTALLED_MAP = "res://addons/" + ReleaseRunner.EXPORT_AUTORUN_DIR + "/installed.json"


## Config value -> list of entries (strings, or `{dir, url}` dicts with a dir); accepts a list or a
## single entry, like exported_require.
static func entries(value) -> Array:
	var out = []
	for e in (value if value is Array else [value]):
		if e is String and e.strip_edges() != "":
			out.append(e.strip_edges())
		elif e is Dictionary and e.get("dir") is String and e.dir.strip_edges() != "":
			var entry = {"dir": e.dir.strip_edges()}
			if e.get("url") is String and e.url.strip_edges() != "":
				entry.url = e.url.strip_edges()
			out.append(entry)
	return out


## {dirs: Array[String] (trailing "/"), specs: Array[String], errors: Array[String]}. `items` are
## entries() output.
## `dev_repos` (repo_id -> res:// dir) is scanned on demand when null; tests pass their own, and
## an `installed_map` path of their own.
static func resolve(items:Array, root:String = "res://addons", dev_repos = null, installed_map:String = INSTALLED_MAP) -> Dictionary:
	var out = {"dirs": [], "specs": [], "errors": []}
	var installed = _read_map(installed_map)
	var url_index = null
	for item in items:
		if item is Dictionary:
			_resolve_pair(item, out)
			continue
		if item.begins_with("res://"):
			if not DirAccess.dir_exists_absolute(item):
				out.errors.append("external dir does not exist: " + item)
				continue
			_add_dir(out.dirs, item)
			continue
		var dep = DepResolver.parse_dep(item)
		if dep == null:
			out.errors.append("external entry is neither a res:// dir nor a require spec: " + item)
			continue
		var dir = String(installed.get(dep.repo_id, ""))
		if dir == "":
			if url_index == null:
				url_index = cfg_url_index(root)
			dir = url_index.get(dep.repo_id, "")
		if dir == "":
			if dev_repos == null:
				dev_repos = DepResolver.scan_dev_repos()
			dir = dev_repos.get(dep.repo_id, "")
		if dir == "":
			out.errors.append("external %s: no local package found; add url= to its package cfg or list its res:// dir" % item)
			continue
		_add_dir(out.dirs, dir)
		out.specs.append(item)
	return out


## A `{dir, url}` entry: the dir as given, its url as the spec - no lookup, the pair is the link.
static func _resolve_pair(item:Dictionary, out:Dictionary) -> void:
	var dir:String = item.dir
	if not dir.begins_with("res://") or not DirAccess.dir_exists_absolute(dir):
		out.errors.append("external dir does not exist: " + dir)
		return
	var spec = DepResolver.external_entry_spec(item)
	if spec != "" and DepResolver.parse_dep(spec) == null:
		out.errors.append("external %s: url is not a require spec: %s" % [dir, item.url])
		return
	_add_dir(out.dirs, dir)
	if spec != "" and not spec in out.specs:
		out.specs.append(spec)


## repo_id of the package cfg url= in `dir`, or "".
static func dir_repo_id(dir:String) -> String:
	var path = PackageCfg.find(dir)
	if path == "":
		return ""
	var url = DepResolver.unquote(String(PackageCfg.section(FileAccess.get_file_as_string(path)).get("url", "")))
	return DepResolver.repo_id_from_url(url)


## Set of repo_ids the parseable `specs` name.
static func repo_ids(specs:Array) -> Dictionary:
	var ids = {}
	for spec in specs:
		var dep = DepResolver.parse_dep(String(spec))
		if dep != null:
			ids[dep.repo_id] = true
	return ids


## repo_id -> res:// dir for every package under `root` whose cfg carries url=.
static func cfg_url_index(root:String = "res://addons") -> Dictionary:
	var out = {}
	for rel:String in PackageDiscovery.discover(root, PackageDiscovery.Filter.ALL):
		var dir = root.path_join(rel)
		var id = dir_repo_id(dir)
		if id != "" and not out.has(id):
			out[id] = dir
	return out


## repo_id -> res:// dir (no trailing "/") for every local package, with resolve()'s precedence:
## install map, then cfg url=, then git origin. Eager, so the git scan always runs unless
## `dev_repos` is passed; resolve() stays lazy for that reason.
static func local_index(root:String = "res://addons", dev_repos = null, installed_map:String = INSTALLED_MAP) -> Dictionary:
	if dev_repos == null:
		dev_repos = DepResolver.scan_dev_repos()
	var out = {}
	for source in [dev_repos, cfg_url_index(root), _read_map(installed_map)]:
		for id in source:
			out[id] = String(source[id]).simplify_path().trim_suffix("/")
	return out


## `specs` merged into `require` without repeating a repo already listed in any spelling.
static func merge_require(require:Array, specs:Array) -> Array:
	var out = require.duplicate()
	var ids = repo_ids(out)
	for spec:String in specs:
		var dep = DepResolver.parse_dep(spec)
		if dep == null or ids.has(dep.repo_id):
			continue
		ids[dep.repo_id] = true
		out.append(spec)
	return out


static func _read_map(path:String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


static func _add_dir(dirs:Array, dir:String) -> void:
	dir = dir.simplify_path().trim_suffix("/") + "/"
	if not dir in dirs:
		dirs.append(dir)
