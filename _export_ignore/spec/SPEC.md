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

## 3. Release uploads (`fixtures/assets.json`)

Which download a require spec installs from a release. Inputs: the release's upload names, whether the
host offers a generated source archive, and the spec.

- Only `.zip` uploads count (case ignored). A host's generated source archive is not an upload.
- `<name>-gdsh.zip` (case ignored) is a gdsh command build, gdpackage's command-only export. It is never
  picked without a glob.
- A source spec takes the generated archive. None is `no_source`.
- A `/release` spec with no glob takes the single upload left after gdsh builds. None left is `none`,
  several are `ambiguous`.
- With a glob, it matches every upload, gdsh builds included. `*` matches any run of characters and `?`
  one character; other glob syntax is unspecified. Nothing matching is `no_match`, several are `ambiguous`.
- Implementations: GDScript `GDPackageSpec.Uploads.pick`, Go `PickUpload`.
- Errors: `no_source`, `none`, `ambiguous`, `no_match`.

## 4. Archive layout and placement (`fixtures/layout.json`)

A release zip (gdpackage's export) holds the package at its install path, `addons/<...>/<name>/`. Its own
`vendor/` holds bundled copies, and `.export_lock.json` lists the repos it bundles.

Placement takes a fetched tree (an extracted zip or a tag's files) and says which folders install where.
There are two modes:
- **install** (gdaddon, `gdpackage install`): any zip, asset packs and bundles included. Everything found
  installs.
- **package** (gdpackage's dependency resolver, gdsh-pkg): exactly the repo's own package, or an error.

Inputs: the relative file list and a cfg reader. Package mode also takes the repo id, and optionally a
`root_default` for a root cfg with no install path. Install mode also takes a fallback `name` and an
optional `pinned` path (the user's chosen install path). Both take `source_archive`: the tree is a host's
generated source archive.

0. **Clean.** Drop junk: anything under `__MACOSX/`, and `.DS_Store`, `Thumbs.db`, `desktop.ini`,
   `ehthumbs.db`. Nothing left is `empty`.
1. **Wrapper.** When every file sits in one top folder, strip it if the tree is a source archive, the
   folder holds a cfg itself, no cfg sits anywhere inside it (an asset pack), or its name is
   version-stamped (`(^|[-_.])v?\d+(\.\d+)+`, e.g. `MyPlugin-1.2.3`). Otherwise it is a layout level such
   as `addons/` or `addon_lib/`, and stays. Only one folder is stripped. The **root name** is the
   stripped folder's name when one was stripped from a tree that is not a source archive (it is the
   author's own folder), else `name`.
2. **Root cfg.** A cfg at the (unwrapped) root makes the whole tree the package. It installs at:
   install mode `pinned`, else the cfg's install path, else `addons/<root name>`;
   package mode the cfg's install path, else `root_default`, else `no_path`.
3. **Candidates.** Under the shallowest `addons/` folder that isn't inside a cfg folder (an export's
   `vendor/addons/` belongs to its package), each child is a candidate: a child with a cfg,
   the top-level cfg folders inside a cfg-less child (a namespace level like `_lib/`), or a cfg-less
   child with none inside (an asset pack), whole. With no `addons/` folder, or one with no child folders,
   the candidates are the tree's top-level cfg folders. A cfg nested inside another cfg's folder
   (`vendor/` included) belongs to that package and is never a candidate.
4. **Choose.** A candidate's default destination is `addons/` plus its path below the `addons/`
   folder, or below the root without one. Its cfg's install path overrides that.
   - install mode: no candidates installs the whole tree at `pinned`, else `addons/<root name>`. One candidate
     installs at `pinned`, else its destination. Several each install at their own destination; `pinned`
     never collapses a bundle.
   - package mode: the one cfg candidate whose `url=` repo id matches. Without a match, the single
     candidate with a cfg, else the single candidate. Several matches, or several candidates and no match,
     are `ambiguous`. No cfg anywhere and no candidate is `no_package`.

An install path is the cfg's (section 1) with `res://` and a trailing `/` trimmed. An absolute path, or one
with a `..` segment, counts as unset. Results are `{src, dest}`: `src` relative to the tree's root,
wrapper included (`""` is the root), `dest` relative to `res://`. Several results come in `src` order.

- Implementations: GDScript `GDPackageSpec.Layout.place`, Go `Place` / `PlaceDir`.
- Errors: `empty`, `no_path`, `no_package`, `ambiguous`.

**Clone.** A `/clone` spec (section 2) installs a `git clone` of the repo's `https://<repo id>.git` at
the branch (the remote's default without `@ref`), `.git` kept. The checkout is the whole repo: no
wrapper, no candidates. It installs at `pinned`, else the root cfg's install path (read once cloned),
else `addons/<repo>`. A git checkout already there is left alone and the install is skipped: it is
updated with git. Any other folder there is replaced.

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

## 7. Versions (`fixtures/versions.json`)

A tag is read as a semver version after normalizing:
- A leading `v` or `V` is optional. A short core is padded with `.0`: `1.2` is `1.2.0`.
- A date (`2024-01-02`) is not a version, and neither is anything semver rejects (`1.2.3.4`, `01.2.0`).
- `-stable`, `-release`, `-final` and `-ga` (case ignored) are stable aliases: `v1.0.2-stable` equals
  `1.0.2` and is not a prerelease. Any other `-suffix` is a prerelease, ordered below its release by
  semver precedence. `+build` never counts.
- Two tags compare only when both are versions.

`@latest` (or no ref) picks from the repo's releases, or from its git tags when it has no releases. A
release counts as a prerelease when the host flags it or its tag has a prerelease suffix. A stable one beats
any prerelease; within a kind the highest version wins, a version beats a tag that isn't one, and a tie
keeps the earlier entry. A `/release` spec on a repo with no releases has no pick.

Requirement selection is Go-MVS on the same compare: each repo gets the highest tag any requirement names,
and a pick on another major line fails (`v0` and `v1` share a line).

- Implementations: GDScript `GDPackageSpec.Versions`, Go `CompareVersions` / `IsVersion` / `IsPrerelease`
  / `PickLatest`.

## 8. Install record (`fixtures/manifest.json`)

Installers record what they install in gdaddon's `addon_manifest.yml`, so either tool can update it.
`gdpackage install` writes to one only when the project already has it.

- **Finding it.** The first `addon_manifest.yml` or `addon_manifest.yaml` in a walk of the project folder:
  names in sorted order, a folder's contents visited where it sorts, hidden folders included, `.godot`
  skipped, at most 5 folders deep. Install paths are relative to `project_root:` (relative to the
  manifest's folder; default that folder).
- **Entries.** A column-0 `key:` line, then its indented `field: value` lines. An installer matches an
  entry by the repo id of its `url`. A match keeps its key and every field the install doesn't own;
  otherwise a new entry keyed by the repo id is appended after a blank line.
- **Fields an install writes.**
  - `url`: the download itself. A release upload's download url; a source tag's archive,
    `https://github.com/{owner}/{repo}/archive/refs/tags/{tag}.zip` or
    `https://codeberg.org/{owner}/{repo}/archive/{tag}.zip`. Other hosts are not recorded.
  - `path` (relative to the project root), `version` (the installed cfg's), `tag`.
  - `name`: the cfg's display name, only when the entry has none.
  - `is_dependency: true` on a new entry installed as another package's dependency.
  - `kind` and `commit` lines are removed: a package install is neither a checkout nor a commit pin.
  - A clone (section 4) records `url` as `https://<repo id>.git`, `tag` as the branch it checked out, and
    `kind: clone` (bare; a new one goes after the key line). Its `commit` line is removed too.
- **Rendering.** `version`, `tag` and `name` are double-quoted (`name` with `\` and `"` escaped); `url` and
  `path` are bare. A new field goes after the key line with the entry's indent (4 spaces by default).
  Every other line is left as it was.
- Implementation: GDScript `GDPackageSpec.Manifest.record`. Errors: `name_taken` (a new entry's key is
  already used by an entry for another url).

## Open

Places where the implementations disagree today. Each is settled by adding a fixture.
1. **Scalar comments.** Go (ini) drops a `; comment` after a scalar value. GDScript keeps it as part of the value.
2. **ini extensions.** Go also reads triple-quoted and backtick values and backslash continuations. GDScript doesn't.
3. **Malformed arrays.** Go fails with the key and line. GDScript reads what it can.
4. **Install record in Go.** Only GDScript implements section 8; gdaddon's own writer is the reference,
   checked end to end.
5. **Valid release.** gdpackage's release verify (compile and boot) and `gdsh-manifest check` each check
   their own subset.
