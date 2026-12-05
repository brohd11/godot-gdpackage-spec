@tool
extends EditorScript
## Runs the shared spec fixtures (_export_ignore/spec/fixtures) against this library. go-gdpackage-spec
## runs the same files, so a case failing here is a disagreement with the spec, not just a bug.
## require.json is checked once the require parser moves into this library (spec phase 2).

const PackageCfg = preload("uid://ddo8w07hts45v") #! resolve GDPackageSpec.Cfg
const FIXTURES = "res://addons/_lib/gdpackage/spec/_export_ignore/spec/fixtures"
const ROOT = "user://gdpackage_spec_fixture_tests"

static var _failures:Array[String] = []
static var _passed:int = 0


static func run_tests() -> Dictionary:
	_failures = []
	_passed = 0
	_run_cfg()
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
