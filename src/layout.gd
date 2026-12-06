#! namespace GDPackageSpec class Layout
@tool
extends RefCounted
## Which folders of a fetched tree install where (SPEC.md section 4). Pure: it works on the tree's
## relative file list plus a cfg reader, so git trees and extracted zips share it. go-gdpackage-spec's
## Place follows the same steps, and both pass fixtures/layout.json. Install mode takes everything a
## zip holds, as gdaddon does; package mode takes exactly the repo's own package.

const PackageCfg = preload("uid://ddo8w07hts45v") #! resolve GDPackageSpec.Cfg
const RequireSpec = preload("uid://c8ab6cubarjx8") #! resolve GDPackageSpec.Require

const MODE_INSTALL = "install"
const MODE_PACKAGE = "package"
const CFG_NAMES = PackageCfg.NAMES
const JUNK_FILES = [".DS_Store", "Thumbs.db", "desktop.ini", "ehthumbs.db"]

const ERR_EMPTY = "empty"
const ERR_NO_PATH = "no_path"
const ERR_NO_PACKAGE = "no_package"
const ERR_AMBIGUOUS = "ambiguous"

static var _stamped:RegEx


static func is_junk(rel_path:String) -> bool:
	return rel_path.begins_with("__MACOSX/") or rel_path.get_file() in JUNK_FILES


## {placements: [{src, dest}]} or {error: <kind>, message}. `files` are paths relative to the tree's
## root; `cfg_value.call(dir, key)` reads a package key (dir, path, url) from the cfg in `dir`.
## opts: mode, repo_id (package), name and pinned (install), root_default (package), source_archive.
## `src` is relative to the same root, wrapper included; `dest` is relative to res://.
static func place(files:Array, cfg_value:Callable, opts:Dictionary) -> Dictionary:
	var mode = opts.get("mode", MODE_PACKAGE)
	var clean:Array[String] = []
	for f in files:
		var path = String(f).trim_prefix("./")
		if path != "" and not path.ends_with("/") and not is_junk(path):
			clean.append(path)
	if clean.is_empty():
		return _fail(ERR_EMPTY, "the package is empty")

	var cfg_dirs = {}
	for f in clean:
		if f.get_file() in CFG_NAMES:
			cfg_dirs[f.get_base_dir()] = true

	var wrapper = _wrapper(clean, cfg_dirs, opts.get("source_archive", false))
	if wrapper != "":
		for i in clean.size():
			clean[i] = clean[i].trim_prefix(wrapper + "/")
		var inner = {}
		for d in cfg_dirs:
			inner["" if d == wrapper else d.trim_prefix(wrapper + "/")] = true
		cfg_dirs = inner
	var root_name = wrapper if wrapper != "" and not opts.get("source_archive", false) else str(opts.get("name", ""))
	var unwrap = func(dir:String) -> String:
		return wrapper if dir == "" else (wrapper.path_join(dir) if wrapper != "" else dir)
	var install_path = func(dir:String) -> String:
		return _install_path(cfg_value, unwrap.call(dir)) if cfg_dirs.has(dir) else ""
	var pinned = _clean_path(str(opts.get("pinned", "")))

	# Root cfg: the whole tree is the package.
	if cfg_dirs.has(""):
		var dest = install_path.call("")
		if mode == MODE_INSTALL:
			dest = _first([pinned, dest, "addons".path_join(root_name)])
		elif dest == "":
			dest = _clean_path(str(opts.get("root_default", "")))
			if dest == "":
				return _fail(ERR_NO_PATH, "cfg at the package root but no path= (or dir=); add path=\"addons/...\" to it")
		return _ok([{"src": wrapper, "dest": dest}])

	# Candidates: the shallowest addons/ folder's children, else the top-level cfg folders.
	var base = _shallowest_addons(clean, cfg_dirs)
	var candidates:Array[String] = []
	if base != "":
		for child in _child_dirs(clean, base):
			var child_dir = base.path_join(child)
			if cfg_dirs.has(child_dir):
				candidates.append(child_dir)
				continue
			var nested = _top_cfg_dirs(cfg_dirs, child_dir)
			if nested.is_empty():
				candidates.append(child_dir) # no cfg at all, e.g. an icon pack
			else:
				candidates.append_array(nested)
	if candidates.is_empty():
		base = ""
		candidates = _top_cfg_dirs(cfg_dirs, "")
	var default_dest = func(c:String) -> String:
		var own = install_path.call(c)
		return own if own != "" else "addons".path_join(c.trim_prefix(base + "/") if base != "" else c)

	if mode == MODE_INSTALL:
		if candidates.is_empty():
			return _ok([{"src": wrapper, "dest": _first([pinned, "addons".path_join(root_name)])}])
		if candidates.size() == 1:
			return _ok([{"src": unwrap.call(candidates[0]), "dest": _first([pinned, default_dest.call(candidates[0])])}])
		var out = []
		for c in candidates:
			out.append({"src": unwrap.call(c), "dest": default_dest.call(c)})
		return _ok(out)

	if candidates.is_empty():
		return _fail(ERR_NO_PACKAGE, "no %s anywhere in the package" % "/".join(CFG_NAMES))
	var repo_id = str(opts.get("repo_id", ""))
	var with_cfg = candidates.filter(func(c): return cfg_dirs.has(c))
	var matching = with_cfg.filter(func(c):
		return repo_id != "" and RequireSpec.repo_id_from_url(cfg_value.call(unwrap.call(c), "url")) == repo_id)
	var chosen = ""
	if matching.size() == 1:
		chosen = matching[0]
	elif matching.size() > 1:
		return _fail(ERR_AMBIGUOUS, "several folders have url= naming %s: %s" % [repo_id, ", ".join(matching)])
	elif with_cfg.size() == 1:
		chosen = with_cfg[0]
	elif with_cfg.is_empty() and candidates.size() == 1:
		chosen = candidates[0]
	else:
		return _fail(ERR_AMBIGUOUS, "several addon folders and none has url= naming %s: %s" % [repo_id, ", ".join(candidates)])
	return _ok([{"src": unwrap.call(chosen), "dest": default_dest.call(chosen)}])


## Package mode with res:// paths, for gdpackage's resolver: {src, dest} or {error: message}.
static func locate(files:Array, repo_id:String, cfg_value:Callable, root_default:String = "") -> Dictionary:
	var placed = place(files, cfg_value, {"mode": MODE_PACKAGE, "repo_id": repo_id, "root_default": root_default})
	if placed.has("error"):
		return {"error": placed.message}
	return {"src": placed.placements[0].src, "dest": "res://" + placed.placements[0].dest}


## The one top folder everything sits in, when it is a wrapper rather than a layout level.
static func _wrapper(files:Array[String], cfg_dirs:Dictionary, source_archive:bool) -> String:
	var top = ""
	for f in files:
		if not "/" in f:
			return ""
		var seg = f.get_slice("/", 0)
		if top == "":
			top = seg
		elif seg != top:
			return ""
	if source_archive or cfg_dirs.has(top) or _top_cfg_dirs(cfg_dirs, top).is_empty():
		return top
	if _stamped == null:
		_stamped = RegEx.create_from_string(r"(^|[-_.])v?\d+(\.\d+)+")
	return top if _stamped.search(top) != null else ""


## Shallowest dir named addons that some file sits under, outside any cfg dir (an export's
## vendor/addons belongs to its package); ties go to the alphabetically first.
static func _shallowest_addons(files:Array[String], cfg_dirs:Dictionary) -> String:
	var best = ""
	var best_depth = -1
	for f in files:
		var segs = f.split("/")
		for i in segs.size() - 1: # the last segment is the file name
			if segs[i] != "addons":
				continue
			var path = "/".join(segs.slice(0, i + 1))
			if cfg_dirs.keys().any(func(d): return d != "" and path.begins_with(d + "/")):
				break
			if best == "" or i < best_depth or (i == best_depth and path < best):
				best = path
				best_depth = i
			break
	return best


static func _child_dirs(files:Array[String], dir:String) -> Array[String]:
	var seen = {}
	for f in files:
		if not f.begins_with(dir + "/"):
			continue
		var rest = f.trim_prefix(dir + "/")
		if "/" in rest:
			seen[rest.get_slice("/", 0)] = true
	var out:Array[String] = []
	out.assign(seen.keys())
	out.sort()
	return out


## Cfg dirs under `under` (or anywhere, for "") that don't sit inside another cfg dir there.
static func _top_cfg_dirs(cfg_dirs:Dictionary, under:String) -> Array[String]:
	var inside:Array[String] = []
	for d in cfg_dirs:
		if d != "" and d != under and (under == "" or d.begins_with(under + "/")):
			inside.append(d)
	var out:Array[String] = []
	for d in inside:
		if not inside.any(func(o): return o != d and d.begins_with(o + "/")):
			out.append(d)
	out.sort()
	return out


## Where a /clone checkout installs (SPEC.md section 4, Clone): `pinned`, else the root cfg's install
## path, else addons/<name>. cfg_value(dir, key) reads the checkout's root cfg ("" before it is cloned).
static func clone_dest(cfg_value:Callable, opts:Dictionary) -> String:
	var pinned = _clean_path(str(opts.get("pinned", "")))
	if pinned != "":
		return pinned
	var declared = _install_path(cfg_value, "")
	return declared if declared != "" else "addons/" + str(opts.get("name", ""))


## The cfg's install path (a non-empty dir= wins over path=), or "" when unset or unsafe.
static func _install_path(cfg_value:Callable, dir:String) -> String:
	var value = String(cfg_value.call(dir, "dir")).strip_edges()
	if value == "":
		value = String(cfg_value.call(dir, "path")).strip_edges()
	return _clean_path(value)


static func _clean_path(value:String) -> String:
	value = value.strip_edges().trim_prefix("res://").trim_suffix("/")
	if value.begins_with("/") or ".." in value.split("/"):
		return ""
	return value


static func _first(values:Array) -> String:
	for v in values:
		if v != "":
			return v
	return ""


static func _ok(placements:Array) -> Dictionary:
	placements.sort_custom(func(a, b): return a.src < b.src)
	return {"placements": placements}


static func _fail(kind:String, message:String) -> Dictionary:
	return {"error": kind, "message": message}
