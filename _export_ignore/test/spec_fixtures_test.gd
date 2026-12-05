@tool
extends EditorScript
## Runs the shared spec fixtures (_export_ignore/spec/fixtures) against this library. go-gdpackage-spec
## runs the same files, so a case failing here is a disagreement with the spec, not just a bug.

const PackageCfg = preload("uid://ddo8w07hts45v") #! resolve GDPackageSpec.Cfg
const RequireSpec = preload("uid://c8ab6cubarjx8") #! resolve GDPackageSpec.Require
const Layout = preload("uid://bqy3lc16g483r") #! resolve GDPackageSpec.Layout
const Uploads = preload("uid://d2suqh74xsti3") #! resolve GDPackageSpec.Uploads
const Versions = preload("uid://bp44cxrn4cdlt") #! resolve GDPackageSpec.Versions
const Manifest = preload("uid://dqcxfom2ijt25") #! resolve GDPackageSpec.Manifest
const FIXTURES = "res://addons/_lib/gdpackage/spec/_export_ignore/spec/fixtures"
const ROOT = "user://gdpackage_spec_fixture_tests"

static var _failures:Array[String] = []
static var _passed:int = 0


static func run_tests() -> Dictionary:
	_failures = []
	_passed = 0
	_run_cfg()
	_run_require()
	_run_layout()
	_run_assets()
	_run_versions()
	_run_manifest()
	var output:Array[String] = ["spec_fixtures: %d passed, %d failed" % [_passed, _failures.size()]]
	for failure in _failures:
		output.append("  FAIL  " + failure)
	return {"result": _failures.size(), "output": output}


func _run() -> void: # EditorScript entry, for running this from the editor
	print("\n".join(run_tests().output))


static func _run_cfg() -> void:
	var cases = _cases("cfg.json")
	for i in cases.size():
		var c:Dictionary = cases[i]
		var dir = ROOT.path_join("cfg_%d" % i)
		_remove_dir(ProjectSettings.globalize_path(dir))
		DirAccess.make_dir_recursive_absolute(dir)
		for file_name in c.input.files:
			var f = FileAccess.open(dir.path_join(file_name), FileAccess.WRITE)
			f.store_string(c.input.files[file_name])
			f.close()
		var got = PackageCfg.dir_info(dir)
		var expect:Dictionary = c.expect
		if expect.has("error"):
			_check("cfg: " + c.name, "no_cfg" if got.is_empty() else "a package", expect.error)
		else:
			for key in expect:
				_check("cfg: %s [%s]" % [c.name, key], got.get(key), expect[key])
	_remove_dir(ProjectSettings.globalize_path(ROOT))


static func _run_require() -> void:
	for c in _cases("require.json"):
		var r = RequireSpec.parse(c.input.spec, c.input.context == "typed")
		if c.expect.has("error"):
			_check("require: " + c.name, "invalid" if r == null else "a spec", c.expect.error)
			continue
		if r == null:
			_check("require: " + c.name, "invalid", "a spec")
			continue
		var got = {"host": r.host, "owner": r.owner, "repo": r.repo, "kind": r.kind, "tag": r.tag,
			"glob": r.glob, "repo_id": r.repo_id()}
		for key in c.expect:
			_check("require: %s [%s]" % [c.name, key], got.get(key), c.expect[key])


static func _run_layout() -> void:
	for c in _cases("layout.json"):
		var files:Dictionary = c.input.files
		# The first cfg in NAMES order is the one read, as on disk.
		var cfg_value = func(dir:String, key:String) -> String:
			for nm in PackageCfg.NAMES:
				var path = dir.path_join(nm) if dir != "" else nm
				if files.has(path):
					return PackageCfg.unquote(str(PackageCfg.section(files[path]).get(key, "")))
			return ""
		var got = Layout.place(files.keys(), cfg_value, c.input)
		if c.expect.has("error"):
			_check("layout: " + c.name, got.get("error", "placements %s" % JSON.stringify(got.get("placements"))), c.expect.error)
		else:
			_check("layout: " + c.name, got.get("placements", "error %s: %s" % [got.get("error"), got.get("message")]), c.expect.placements)


static func _run_assets() -> void:
	for c in _cases("assets.json"):
		var req = RequireSpec.parse(c.input.spec)
		if req == null:
			_check("assets: " + c.name, "invalid spec", "a spec")
			continue
		var got = Uploads.pick(c.input.uploads, c.input.generated, req)
		if c.expect.has("error"):
			_check("assets: " + c.name, got.get("error", "pick %s" % got.get("pick")), c.expect.error)
		else:
			_check("assets: " + c.name, got.get("pick", "error %s" % got.get("error")), c.expect.pick)


static func _run_versions() -> void:
	for c in _cases("versions.json"):
		var input:Dictionary = c.input
		match input.op:
			"compare":
				var order = Versions.compare(input.a, input.b)
				_check("versions: " + c.name, "incomparable" if order == Versions.INCOMPARABLE else order, c.expect.order)
			"is_prerelease":
				_check("versions: " + c.name, Versions.is_prerelease(input.tag), c.expect.prerelease)
			"latest":
				var i = Versions.latest(input.releases)
				_check("versions: " + c.name, "none" if i == -1 else input.releases[i].tag, c.expect.pick)


static func _run_manifest() -> void:
	for c in _cases("manifest.json"):
		var got = Manifest.record(c.input.text, c.input.rec)
		if c.expect.has("error"):
			_check("manifest: " + c.name, got.get("error", "text"), c.expect.error)
		else:
			_check("manifest: " + c.name, got.get("text", "error %s" % got.get("message")), c.expect.text)


static func _cases(file_name:String) -> Array:
	var text = FileAccess.get_file_as_string(FIXTURES.path_join(file_name))
	var data = JSON.parse_string(text)
	if not data is Dictionary or not data.get("cases") is Array:
		_failures.append("%s: missing or not a fixture file" % file_name)
		return []
	return data.cases


# JSON arrays arrive untyped; compare arrays by items so Array[String] results match.
static func _check(label:String, actual, expected) -> void:
	var same = actual == expected
	if actual is Array and expected is Array:
		same = Array(actual) == Array(expected)
	if same:
		_passed += 1
	else:
		_failures.append("%s: expected %s, got %s" % [label, JSON.stringify(expected), JSON.stringify(actual)])


static func _remove_dir(path:String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub in DirAccess.get_directories_at(path):
		_remove_dir(path.path_join(sub))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
