#! namespace GDPackageSpec class Versions
@tool
extends RefCounted
## Tag versions (SPEC.md section 7): semver precedence over a normalized tag. A leading v is optional,
## a short core is padded (1.2 -> 1.2.0), and -stable/-release/-final/-ga are stable aliases equal to
## the bare version. Any other -suffix is a prerelease. A port of gdaddon's internal/version, which
## go-gdpackage-spec now owns; both pass fixtures/versions.json.

const INCOMPARABLE = -99
const STABLE_ALIASES = ["-stable", "-release", "-final", "-ga"]

static var _semver:RegEx
static var _date:RegEx


## 1 / 0 / -1, or INCOMPARABLE when either tag isn't a version. Build metadata never counts.
static func compare(a:String, b:String) -> int:
	var x = _parse(a)
	var y = _parse(b)
	if x.is_empty() or y.is_empty():
		return INCOMPARABLE
	for i in 3:
		if x.core[i] != y.core[i]:
			return 1 if x.core[i] > y.core[i] else -1
	return _compare_pre(x.pre, y.pre)


static func is_valid(tag:String) -> bool:
	return not _parse(tag).is_empty()


## A valid version with a prerelease suffix that is not a stable alias.
static func is_prerelease(tag:String) -> bool:
	var v = _parse(tag)
	return not v.is_empty() and not v.pre.is_empty()


## [major, minor, patch], or [] when not a version.
static func parts(tag:String) -> Array[int]:
	var v = _parse(tag)
	var out:Array[int] = []
	if not v.is_empty():
		out.assign(v.core)
	return out


## Go's compatibility line: v0 and v1 share one, each later major is its own. -1 when not a version.
static func major_line(tag:String) -> int:
	var p = parts(tag)
	return -1 if p.is_empty() else maxi(p[0], 1)


## Index of the @latest pick among [{tag, prerelease}], or -1 for none: a stable release beats any
## prerelease; within a kind the highest version wins, and a version beats a tag that isn't one.
## Ties keep the earlier entry (gdaddon LatestRelease).
static func latest(releases:Array) -> int:
	var best = -1
	for i in releases.size():
		if best == -1:
			best = i
			continue
		var b_pre = _is_pre_release(releases[best])
		var r_pre = _is_pre_release(releases[i])
		if b_pre and not r_pre:
			best = i
			continue
		if b_pre != r_pre:
			continue
		var b_tag = str(releases[best].get("tag", ""))
		var r_tag = str(releases[i].get("tag", ""))
		var order = compare(r_tag, b_tag)
		if (order != INCOMPARABLE and order > 0) or (not is_valid(b_tag) and is_valid(r_tag)):
			best = i
	return best


static func _is_pre_release(release:Dictionary) -> bool:
	return bool(release.get("prerelease", false)) or is_prerelease(str(release.get("tag", "")))


## {core: [maj, min, patch], pre: [identifiers]} after normalizing, or {} when not a version.
static func _parse(tag:String) -> Dictionary:
	if _semver == null:
		_semver = RegEx.create_from_string(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$")
		_date = RegEx.create_from_string(r"^\d{4}-\d{2}-\d{2}$")
	var v = tag.strip_edges()
	if v.begins_with("v") or v.begins_with("V"):
		v = v.substr(1)
	if _date.search(v) != null:
		return {}
	var cut = -1
	for i in v.length():
		if v[i] == "-" or v[i] == "+":
			cut = i
			break
	var core = v if cut < 0 else v.substr(0, cut)
	var suffix = "" if cut < 0 else v.substr(cut)
	while core.count(".") < 2:
		core += ".0"
	var m = _semver.search(core + suffix)
	if m == null:
		return {}
	var pre:Array = []
	if m.get_string(4) != "":
		pre = Array(m.get_string(4).split("."))
		for id in pre:
			if _is_num(id) and id.length() > 1 and id.begins_with("0"):
				return {} # semver forbids leading zeros in numeric identifiers
		if ("-" + m.get_string(4)).to_lower() in STABLE_ALIASES:
			pre = []
	return {"core": [m.get_string(1).to_int(), m.get_string(2).to_int(), m.get_string(3).to_int()], "pre": pre}


## Semver prerelease precedence: none beats any; numeric ids compare as numbers and sort before
## alphanumeric ones; a shorter list of equal ids is lower.
static func _compare_pre(a:Array, b:Array) -> int:
	if a.is_empty() or b.is_empty():
		return 0 if a.size() == b.size() else (1 if a.is_empty() else -1)
	for i in mini(a.size(), b.size()):
		var x:String = a[i]
		var y:String = b[i]
		if x == y:
			continue
		var xn = _is_num(x)
		var yn = _is_num(y)
		if xn and yn:
			return 1 if x.to_int() > y.to_int() else -1
		if xn != yn:
			return -1 if xn else 1
		return 1 if x > y else -1
	return 0 if a.size() == b.size() else (1 if a.size() > b.size() else -1)


static func _is_num(id:String) -> bool:
	for c in id:
		if c < "0" or c > "9":
			return false
	return id != ""
