#! namespace GDPackageSpec class Require
@tool
extends RefCounted
## One require spec, `[host/]owner/repo[/source|/release|/clone][@ref[:glob]]` (SPEC.md section 2).
## go-gdpackage-spec's ParseRequire reads the same grammar, and both pass fixtures/require.json.
## A `declared` spec comes from a cfg's require list. A `typed` one comes from the user at
## install time, and only that kind may ask for a /clone checkout.

const DEFAULT_HOST = "github.com"
const KIND_SOURCE = "source"
const KIND_RELEASE = "release"
const KIND_CLONE = "clone"
const LATEST = "latest" # reserved ref: the newest non-prerelease
const LEGACY_CLONE_PREFIX = "clone:" # old spelling, read as plain source

var host:String = DEFAULT_HOST
var owner:String
var repo:String
var kind:String = KIND_SOURCE
var tag:String # a branch for KIND_CLONE; "" pins nothing
var glob:String # which /release upload, when there are several


## The parsed spec, or null when `spec` isn't one. `typed` allows /clone.
static func parse(spec:String, typed:bool = false):
	spec = spec.strip_edges().trim_prefix(LEGACY_CLONE_PREFIX)
	var path = spec
	var r = new()
	var at = spec.rfind("@")
	if at >= 0:
		path = spec.substr(0, at)
		r.tag = spec.substr(at + 1).strip_edges()
		var colon = r.tag.find(":")
		if colon >= 0: # git forbids `:` in tags, so this split is unambiguous
			r.glob = r.tag.substr(colon + 1).strip_edges()
			r.tag = r.tag.substr(0, colon).strip_edges()
			if r.glob == "":
				return null

	# A first segment is a host only with a dot, keeping `owner/repo/release` apart from `host/owner/repo`.
	var parts = Array(path.strip_edges().lstrip("/").rstrip("/").split("/"))
	if parts.size() >= 3 and "." in parts[0]:
		r.host = parts.pop_front()
	if parts.size() == 3:
		r.kind = parts.pop_back()
	if parts.size() != 2 or parts[0] == "" or parts[1] == "" or ":" in parts[0] + parts[1]:
		return null # a colon is only allowed in the host, as a port
	r.owner = parts[0]
	r.repo = parts[1]

	match r.kind:
		KIND_SOURCE, KIND_RELEASE:
			pass
		KIND_CLONE:
			if not typed or is_latest(r.tag):
				return null
		_:
			return null
	if r.glob != "" and (r.kind != KIND_RELEASE or r.tag == ""):
		return null
	return r


static func is_latest(ref:String) -> bool:
	return ref.to_lower() == LATEST


## `host/owner/repo` in lower case, `www.` and `.git` dropped: how dependencies match.
static func repo_id_of(host_name:String, owner_name:String, repo_name:String) -> String:
	return ("%s/%s/%s" % [host_name.trim_prefix("www."), owner_name, repo_name.trim_suffix(".git")]).to_lower()


func url() -> String:
	return "https://%s/%s/%s" % [host, owner, repo]


func repo_id() -> String:
	return repo_id_of(host, owner, repo)
