# GDPackage spec

What makes a folder a Godot package, how a package names its dependencies, and how a release is
installed. Every tool that reads, builds or installs packages follows this file:

- GDScript: [godot-gdpackage-spec](https://github.com/brohd11/godot-gdpackage-spec) (gdpackage, `gdpackage install`)
- Go: [go-gdpackage-spec](https://github.com/brohd11/go-gdpackage-spec) (gdaddon, gdsh-pkg)

The cases in `fixtures/` are part of the spec. Each implementation runs them in its own tests. When
this text and a fixture disagree, the fixture is the bug report. The spec's version is this repo's
tag. A consumer states which tag it passes.

Fixture files are JSON: `{"spec": "<area>", "cases": [{"name", "input", "expect"}]}`. An
`expect` holds only the fields a case checks. A failure is `{"error": "<kind>"}`, where kind is a word
from the area's list below, never message text.

## 1. Package cfg (`fixtures/cfg.json`)

- **File.** A folder is a package when it holds one of `plugin.cfg`, `package.cfg`, `addon.cfg`,
  `version.cfg`. The first in that order is the only one read. More than one is a mistake that tools
  may warn about. `addon.cfg` and `version.cfg` are legacy.
- **Sections.** Package keys live in `[package]`, `[addon]` or `[plugin]`. They merge key by key, with
  earlier sections winning, so a `plugin.cfg` keeps Godot's `[plugin]` keys beside package metadata.
  Other sections (`[namespace]`, ...) and keys before the first section are not package keys.
  `[addon]` is legacy.
- **Values.** Strings are double-quoted. Readers trim the surrounding quotes, and a bare value reads as
  itself. Lines starting with `;` or `#` are comments.
- **Arrays** are Godot array literals. They may span lines and end with a trailing comma, and a `;` or `#`
  comment may follow any item. Inside a quoted item, `,` `[` `]` `;` `#` are plain characters.
- **Keys.**

  | key | meaning |
  |---|---|
  | `name` | display name |
  | `version` | the package version, matching its release tag without a leading `v` |
  | `url` | the package's repo |
  | `path` | install path relative to `res://`, e.g. `addons/_lib/util_r` |
  | `dir` | gdaddon's spelling of `path`. A non-empty `dir` wins. |
  | `require` | array of require specs (section 2). `deps` is its legacy name. A `require` key that is present wins, even when empty. |

  The **install name** is the last segment of the install path, trailing `/` ignored. Packages
  that find each other as sibling folders (gdsh command roots) go by it.
- Errors: `no_cfg`.

## 2. Require specs (`fixtures/require.json`)

`[host/]owner/repo[/source|/release|/clone][@ref[:glob]]`

- The first of three or more segments is a host only when it contains a dot. That keeps
  `owner/repo/release` apart from `host/owner/repo`. The default host is `github.com`. A host may
  carry a port (`git.example.com:8080`). A `:` anywhere else in the path is invalid.
- `/source` (or no marker) is the tag's source tree. `/release` is the tag's uploaded release asset,
  for what can't be rebuilt from source. `/clone` is a live checkout at a branch: only a spec typed at
  install time may ask for one (context `typed`), never a cfg `require` (context `declared`).
- `@ref` is a tag (a branch for `/clone`). `@latest`, in any case, is reserved: it means the newest
  non-prerelease, and a clone can't ask for it. No `@ref` pins nothing.
- `:glob` picks one `/release` upload by name. It needs both `/release` and a tag, and it can't be
  empty. git forbids `:` in tags, so the split is unambiguous.
- The legacy prefix `clone:` is read as plain source. Surrounding whitespace is ignored.
- The **repo id** is `host/owner/repo` in lower case, with a leading `www.` and a trailing `.git`
  dropped. Dependencies match by it.
- Implementations: GDScript `GDPackageSpec.Require.parse(spec, typed)`, Go `ParseRequire` /
  `ParseTypedRequire`.
- Errors: `invalid`.

## 3. Release uploads (`fixtures/assets.json`, phase 3)

- Only `.zip` uploads count. A host's generated source archive is not an upload.
- `<name>-gdsh.zip` is a gdsh command build (gdpackage's command-only export). It is never picked
  without a glob.
- With no glob, a `/release` spec takes the single remaining upload. None left is `none`, several are
  `ambiguous`. A source spec, or a release with no uploads at all, uses the generated archive.
- With a glob, it matches every upload, gdsh builds included. A glob that matches nothing is an error
  listing the uploads.

## 4. Archive layout and placement (`fixtures/layout.json`, phase 3)

A release zip (gdpackage's export) holds the package at its install path, `addons/<...>/<name>/`.
Its own `vendor/` holds bundled copies, and `.export_lock.json` lists the repos it bundles. An optional
single wrapper folder is ignored. Where a fetched tree installs is still decided three ways (see Open).

## 5. Valid release

A release `vX` is valid when:
- exactly one package resolves from its archive, with no cfg nested in another;
- that cfg's `version` equals `X`;
- its `require` lists only what the archive doesn't bundle (the export rewrites it);
- (a gdsh build, for gdsh-pkg) the package root also holds `cmd/manifest.gd`.

## 6. Dev folders

- `_export_ignore/` (preferred) or `export_ignore/` beside a package's source: export config
  (`export.yml`, `plugin_export.yml`, `plugin_export.yaml`, `plugin_export.json`), `doc/`, `test/`, and
  this spec's `spec/`. Never exported.
- Docs written in `<export-ignore>/doc/` ship as `.doc/`, which Godot never imports.

## 7. Versions

A leading `v` is ignored. Dot-separated parts compare numerically, and a missing part counts as 0.
Requirement selection is Go-MVS: each repo gets the highest tag any requirement names, and a pick
on another major line fails (`v0` and `v1` share a line).

## Open

Places where the implementations disagree today. Each is settled by adding a fixture.
1. **Scalar comments.** Go (ini) drops a `; comment` after a scalar value. GDScript keeps it as part of the value.
2. **ini extensions.** Go also reads triple-quoted and backtick values and backslash continuations. GDScript doesn't.
3. **Malformed arrays.** Go fails with the key and line. GDScript reads what it can.
4. **Placement.** There are three rules: gdaddon `resolveInstall` (any zip, asset packs too), gdpackage
   `package_layout.gd` (a port of it that fails on a root cfg without `path`, and keeps only the bundle folder whose
   `url` names the repo), and gdsh-pkg `PackageRoot` (the shallowest cfg, an error on ties).
5. **Uploads.** Only gdaddon implements section 3. gdsh-pkg's index pins an asset by exact name.
6. **Valid release.** gdpackage's release verify (compile and boot) and `gdsh-manifest check` each check
   their own subset.
