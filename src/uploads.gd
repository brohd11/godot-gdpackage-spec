#! namespace GDPackageSpec class Uploads
@tool
extends RefCounted
## Which download of a release a require spec installs (SPEC.md section 3). go-gdpackage-spec's
## PickUpload follows the same rules, and both pass fixtures/assets.json. A gdsh build is a
## plugin's command-only export, so only a glob may pick it.

const RequireSpec = preload("uid://c8ab6cubarjx8") #! resolve GDPackageSpec.Require

const GENERATED = "@generated" # the pick when the host's generated source archive is the answer
const GDSH_BUILD_SUFFIX = "-gdsh.zip"

const ERR_NO_SOURCE = "no_source"
const ERR_NONE = "none"
const ERR_AMBIGUOUS = "ambiguous"
const ERR_NO_MATCH = "no_match"


static func is_gdsh_build(name:String) -> bool:
	return name.to_lower().ends_with(GDSH_BUILD_SUFFIX)


static func is_upload(name:String) -> bool:
	return name.to_lower().ends_with(".zip")


## {pick: <upload name or GENERATED>} or {error: <kind>, message}. `req` is a parsed RequireSpec;
## `generated` says whether the host offers a source archive for the tag.
static func pick(names:Array, generated:bool, req) -> Dictionary:
	if req.kind != RequireSpec.KIND_RELEASE:
		if generated:
			return {"pick": GENERATED}
		return _fail(ERR_NO_SOURCE, "%s has no source archive" % req.tag)
	var uploads = names.map(func(n): return str(n)).filter(is_upload)
	var listed = ", ".join(uploads) if not uploads.is_empty() else "no uploads"
	if req.glob != "":
		var matched = uploads.filter(func(n): return n.match(req.glob))
		if matched.size() == 1:
			return {"pick": matched[0]}
		if matched.is_empty():
			return _fail(ERR_NO_MATCH, "no upload of %s matches '%s' (%s)" % [req.tag, req.glob, listed])
		return _fail(ERR_AMBIGUOUS, "'%s' matches %d uploads of %s (%s); narrow the glob" % [
			req.glob, matched.size(), req.tag, ", ".join(matched)])
	var addon = uploads.filter(func(n): return not is_gdsh_build(n))
	if addon.size() == 1:
		return {"pick": addon[0]}
	if addon.is_empty():
		if not uploads.is_empty():
			return _fail(ERR_NONE, "%s uploads only gdsh command builds (*-gdsh.zip); pick one with :<glob>" % req.tag)
		return _fail(ERR_NONE, "%s has no uploaded release asset; drop /release to use the source" % req.tag)
	return _fail(ERR_AMBIGUOUS, "%s has %d uploads (%s), so there is no automatic pick; pin one with /release@%s:<asset glob>, or drop /release to build from source" % [
		req.tag, addon.size(), ", ".join(addon), req.tag])


static func _fail(kind:String, message:String) -> Dictionary:
	return {"error": kind, "message": message}
