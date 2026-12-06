#! namespace GDPackageSpec class Manifest
@tool
extends RefCounted
## gdaddon's addon_manifest.yml (SPEC.md section 8): where installs are recorded so gdaddon can see and
## update them. Edited line by line as gdaddon does, so everything an install doesn't own stays
## byte-identical. record() is pure and runs fixtures/manifest.json; gdaddon's writer is the reference.

const RequireSpec = preload("uid://c8ab6cubarjx8") #! resolve GDPackageSpec.Require

const NAMES = ["addon_manifest.yml", "addon_manifest.yaml"]
const MAX_DEPTH = 5
const PROJECT_ROOT_KEY = "project_root"
const DEFAULT_INDENT = "    "
const ERR_NAME_TAKEN = "name_taken"
const KIND_CLONE = "clone"
const KIND_LINE = "kind: clone"


## The manifest under `dir` (an absolute or res:// dir), or "". gdaddon's walk: names in sorted order,
## a folder's contents visited where it sorts, hidden folders included, .godot skipped, folders at
## most MAX_DEPTH below `dir`.
static func find(dir:String, _depth:int = 0) -> String:
	var da = DirAccess.open(dir)
	if da == null:
		return ""
	da.include_hidden = true
	var names = {}
	for f in da.get_files():
		names[f] = false
	for d in da.get_directories():
		names[d] = true
	var sorted = names.keys()
	sorted.sort()
	for nm in sorted:
		if not names[nm]:
			if nm in NAMES:
				return dir.path_join(nm)
			continue
		if nm == ".godot" or _depth + 1 > MAX_DEPTH:
			continue
		var found = find(dir.path_join(nm), _depth + 1)
		if found != "":
			return found
	return ""


## The dir install paths are relative to: `project_root:` joined to the manifest's folder.
static func project_dir(manifest_path:String, text:String) -> String:
	var base = manifest_path.get_base_dir()
	for line in text.split("\n"):
		if line.begins_with(PROJECT_ROOT_KEY + ":"):
			var value = _unquote(line.substr(PROJECT_ROOT_KEY.length() + 1).strip_edges())
			return base.path_join(value).simplify_path() if value != "" else base
	return base


## Entries as [{key, url, path, start, end}], `end` exclusive (gdaddon's findEntryBlock).
static func entries(text:String) -> Array:
	var lines = text.split("\n")
	var out = []
	for i in lines.size():
		var key = _entry_key(lines[i])
		if key == "":
			continue
		var entry = {"key": key, "url": "", "path": "", "start": i, "end": lines.size()}
		for j in range(i + 1, lines.size()):
			if lines[j].strip_edges() == "":
				continue
			if not _indented(lines[j]):
				entry.end = j
				break
			var field = _field(lines[j])
			if field.key in ["url", "path"]:
				entry[field.key] = _unquote(field.value)
		out.append(entry)
	return out


## The text with `rec` recorded: {text, key}, or {error, message}. rec = {url, path, version, tag,
## name, dependency, kind}; kind "clone" records a checkout, anything else a package. An entry whose
## url names the same repo is updated in place (its key, name and other fields kept); otherwise a new
## entry keyed by the repo id is appended.
static func record(text:String, rec:Dictionary) -> Dictionary:
	var clone = rec.get("kind", "") == KIND_CLONE
	var repo_id = RequireSpec.repo_id_from_url(str(rec.get("url", "")))
	var found = {}
	for e in entries(text):
		if repo_id != "" and RequireSpec.repo_id_from_url(e.url) == repo_id:
			found = e
			break
	if found.is_empty():
		return _append(text, rec, repo_id)

	var lines = Array(text.split("\n"))
	var indent = DEFAULT_INDENT
	var seen = {}
	var drop = []
	for i in range(found.start + 1, found.end):
		var field = _field(lines[i])
		if field.is_empty():
			continue
		indent = field.indent
		seen[field.key] = true
		if field.key == "kind" and clone:
			lines[i] = indent + KIND_LINE
		elif field.key in ["kind", "commit"]:
			drop.append(i) # a package install is neither a checkout nor a commit pin
		elif field.key in ["url", "path", "version", "tag"] and str(rec.get(field.key, "")) != "":
			lines[i] = _render(indent, field.key, str(rec[field.key]))
	for j in range(drop.size() - 1, -1, -1):
		lines.remove_at(drop[j])
	var inserts = []
	if clone and not seen.has("kind"):
		inserts.append(indent + KIND_LINE) # gdaddon's SetKind puts a new kind first
	for key in ["url", "path", "version", "tag"]:
		if not seen.has(key) and str(rec.get(key, "")) != "":
			inserts.append(_render(indent, key, str(rec[key])))
	if not seen.has("name") and str(rec.get("name", "")) != "":
		inserts.append(_render(indent, "name", str(rec.name)))
	for j in range(inserts.size() - 1, -1, -1):
		lines.insert(found.start + 1, inserts[j])
	return {"text": "\n".join(lines), "key": found.key}


static func _append(text:String, rec:Dictionary, key:String) -> Dictionary:
	if key == "":
		return {"error": "invalid", "message": "no repo in %s" % rec.get("url", "")}
	for line in text.split("\n"):
		if _entry_key(line) == key:
			return {"error": ERR_NAME_TAKEN, "message": "%s is already a manifest entry for another url" % key}
	var out = text.rstrip("\n")
	out = (out + "\n\n") if out.strip_edges() != "" else ""
	out += key + ":\n"
	if rec.get("kind", "") == KIND_CLONE:
		out += DEFAULT_INDENT + KIND_LINE + "\n"
	for field in ["url", "path", "name", "version", "tag"]:
		if str(rec.get(field, "")) != "":
			out += _render(DEFAULT_INDENT, field, str(rec[field])) + "\n"
	if rec.get("dependency", false):
		out += DEFAULT_INDENT + "is_dependency: true\n"
	return {"text": out, "key": key}


## gdaddon's rendering: version and tag double-quoted, name YAML-quoted, url and path bare.
static func _render(indent:String, key:String, value:String) -> String:
	match key:
		"version", "tag":
			return '%s%s: "%s"' % [indent, key, value]
		"name":
			return '%sname: "%s"' % [indent, value.replace("\\", "\\\\").replace("\"", "\\\"")]
	return "%s%s: %s" % [indent, key, value]


## A column-0 `key:` line with no value, other than project_root and comments; else "".
static func _entry_key(line:String) -> String:
	if line == "" or _indented(line) or line.begins_with("#"):
		return ""
	var colon = line.rfind(":")
	if colon < 1 or line.substr(colon + 1).strip_edges() != "":
		return ""
	var key = line.substr(0, colon).strip_edges()
	return "" if key == PROJECT_ROOT_KEY else _unquote(key)


## {indent, key, value} of an indented `key: value` line, or {}.
static func _field(line:String) -> Dictionary:
	var trimmed = line.lstrip(" \t")
	var indent = line.substr(0, line.length() - trimmed.length())
	var colon = trimmed.find(":")
	if indent == "" or colon < 1:
		return {}
	return {"indent": indent, "key": trimmed.substr(0, colon), "value": trimmed.substr(colon + 1).strip_edges()}


static func _indented(line:String) -> bool:
	return line.begins_with(" ") or line.begins_with("\t")


static func _unquote(s:String) -> String:
	if s.length() >= 2 and s[0] in ["\"", "'"] and s[-1] == s[0]:
		return s.substr(1, s.length() - 2)
	return s
