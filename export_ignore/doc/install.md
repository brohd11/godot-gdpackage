# Installing packages

`gdpackage install` adds a package to the project without gdaddon. It places files where gdaddon would and records the install where gdaddon looks, so either tool can update the package later.

```text
gdpackage install [--require] [--no-manifest] [--force] <spec>
```

## The spec

`<spec>` is a require spec, as in a cfg's `require=` list: `[host/]owner/repo[/release|/clone][@tag[:glob]]`. See [Releases](releases.md#build-requirements).

- `owner/repo@v1.2.0` installs that tag's source.
- `owner/repo/release@v1.2.0` installs the release's uploaded zip. When a release ships several, `:<glob>` picks one. A command-only `*-gdsh.zip` is never picked without a glob.
- With no tag, or `@latest`, the newest stable release is used. A repo without releases falls back to its newest stable git tag; `/release` then fails. Prerelease tags (`-beta`, `-rc.1`) are skipped. `-stable`, `-release`, `-final` and `-ga` count as stable.
- `owner/repo/clone@branch` installs a git checkout of that branch (the default branch without `@branch`), `.git` kept. See [Clones](#clones). Only an install can ask for one, never a cfg's `require=`.

## Where it goes

The package's own cfg decides: a cfg with `path=` installs there. A zip holding an `addons/` folder installs each folder under it at the same path. A zip of loose files installs under `addons/<folder or repo name>`. A bundle of several folders writes the repo's own folder and adds the others only when they're missing, so a copy you manage separately is never replaced.

A folder with no cfg (an icon pack, for example) gets a small `package.cfg` recording its version and source, as gdaddon does.

Installing a version that is already there does nothing; `--force` reinstalls it. A different version replaces the folder.

## Clones

A clone installs at the manifest's pinned `path`, else its cfg's `path=`, else `addons/<repo>`. You update it with git afterwards: installing again leaves an existing checkout alone, even with `--force`. A plain folder at that path (an earlier package install) is replaced.

In the manifest it is recorded as gdaddon records one: `kind: clone`, `url` the repo's `.git` url, and the checked-out branch as `tag`.

## Requirements

Without `--require`, only the named package is installed, and any requirements its cfg declares are listed.

With `--require`, they are resolved the way a release build resolves them: each repo gets the highest tag anything requires, and a pick on another major version fails. A requirement installs at its own `path=`. A newer copy already in the project is always kept. The same version is reinstalled only with `--force`.

## The manifest

When the project has an `addon_manifest.yml` (or `.yaml`, up to 5 folders deep, the one gdaddon uses), each install is recorded in it:

- An entry for the same repo is updated in place: `url`, `path`, `version` and `tag`, plus `name` when it has none. Its key and other fields (`lock`, `category`, ...) stay. A pinned `path` there decides where the package installs.
- Otherwise a new entry keyed `github.com/owner/repo` is added. Requirements installed with `--require` are marked `is_dependency: true`.
- `url` is what gdaddon would download: the release zip, or the tag's source archive on GitHub or Codeberg. An install from another host is not recorded.

No manifest is created when there is none. `--no-manifest` skips recording.

## From a script

The command wraps `GDPackageInstall.Installer` (`res://addons/_lib/gdpackage/install`):

```gdscript
var result = GDPackageInstall.Installer.new().install("owner/repo@v1.0.0", {"require": true})
# result: {installed: [{repo_id, tag, path, version}], skipped, notes, warnings, errors}
```

## Apps in CI

A Godot app that uses packages, rather than being one, has no cfg for the release and test workflows to build from. In its own jobs the `gather-deps` action installs its dependencies in place, as one step:

```yaml
steps:
  - uses: actions/checkout@v7
    with:
      persist-credentials: false
  - id: deps
    uses: brohd11/godot-gdpackage/.github/actions/gather-deps@main
    with:
      require: |
        brohd11/godot-asset-browser-lib@v0.1.0
      godot-version: "4.8-stable"
      token: ${{ secrets.GDPACKAGE_DEPS_TOKEN || github.token }}
  - run: '"${{ steps.deps.outputs.godot-bin }}" --headless --path . --import'
```

- `require` lists specs, one per line. Each installs with the requirements it declares, resolved as `--require` resolves them. With several, each requirement ends at the highest tag any of them needs.
- `manifest: addon_manifest.yml` installs each manifest entry instead, at the tag it records, without resolving requirements (`deps: true` turns that on). Clones aren't installed: a `kind: clone` entry installs the tag of its recorded `version`. That version can be behind what the checkout at its branch holds, so prefer `require` for builds.
- Only install paths are written. Project files are left alone, and the manifest isn't updated. Packages arrive whole, `.uid` files and `_export_ignore/` included, so their own tests can run.
- Godot is installed and cached for `godot-version`, and its path is the `godot-bin` output, for the import, tests and exports that follow. Pass `godot-bin` instead to use one already installed. Linux and macOS runners; on macOS the binary is the one inside `Godot.app`.
- `brohd11/godot-gdpackage/.github/actions/godot@main` installs Godot the same way, for jobs that need Godot without dependencies.
- `token` reads private dependencies, as in [Private dependencies](releases.md#private-dependencies). Git authentication is set globally for the rest of the job.
- `installed` outputs the installs as JSON. `exporter-version` pins the export lib release the install runs with (0.1.3 or newer).

