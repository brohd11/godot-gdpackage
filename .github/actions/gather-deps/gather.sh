#!/usr/bin/env bash
# The gather-deps action's steps; see action.yml for the inputs, read here from the environment.
#   gather.sh prepare     checks the inputs; writes target, args and hash to $GITHUB_OUTPUT
#   gather.sh toolchain   puts a released export lib in $WS, a scratch project run by $GODOT
#   gather.sh install     runs its install_cli.gd on the target; writes installed to $GITHUB_OUTPUT
set -euo pipefail

# Oldest Godot the export lib runs on, as in setup.
GODOT_FLOOR="4.6"
EXPORT_REPO=brohd11/godot-gdpackage-export
CLI=addons/_lib/gdpackage/export/ci/install_cli.gd

# Where the install lib keeps tag mirrors and release zips: Godot's OS.get_cache_dir(), which on
# macOS ignores XDG_CACHE_HOME.
cache_root() {
  if [ "$RUNNER_OS" = "macOS" ]; then echo "$HOME/Library/Caches/gdpackage"
  else echo "${XDG_CACHE_HOME:-$HOME/.cache}/gdpackage"; fi
}

prepare() {
  local target hash args=()
  if [ -n "$REQUIRE" ] && [ -n "$MANIFEST" ]; then
    echo "::error::gather-deps takes require or manifest, not both"; exit 1
  fi
  if [ -z "$REQUIRE" ] && [ -z "$MANIFEST" ]; then
    echo "::error::gather-deps needs require (specs to install with their requires) or manifest (an addon_manifest.yml)"; exit 1
  fi
  if [ -z "$GODOT_BIN" ] && [ -z "$GODOT_VERSION" ]; then
    echo "::error::gather-deps needs godot-version, or godot-bin for a Godot already installed"; exit 1
  fi
  target=$(cd "${TARGET_DIR:-.}" 2>/dev/null && pwd) || { echo "::error::target-dir $TARGET_DIR doesn't exist"; exit 1; }
  [ -f "$target/project.godot" ] || { echo "::error::no project.godot in target-dir $target"; exit 1; }

  if [ -n "$REQUIRE" ]; then
    local file="$RUNNER_TEMP/gather-deps-require.txt"
    printf '%s\n' "$REQUIRE" > "$file"
    args+=(--require-file "$file")
    hash=$(shasum -a 256 "$file" | cut -c1-16)
  else
    local manifest
    manifest=$(cd "$(dirname "$MANIFEST")" 2>/dev/null && echo "$PWD/$(basename "$MANIFEST")") || true
    [ -n "$manifest" ] && [ -f "$manifest" ] || { echo "::error::no manifest at $MANIFEST"; exit 1; }
    args+=(--manifest "$manifest")
    hash=$(shasum -a 256 "$manifest" | cut -c1-16)
  fi
  case "$DEPS" in
    "") ;;
    true) args+=(--deps) ;;
    false) args+=(--no-deps) ;;
    *) echo "::error::deps is true, false or empty (require: true, manifest: false), not \"$DEPS\""; exit 1 ;;
  esac
  [ "$FORCE" != "true" ] || args+=(--force)
  {
    echo "target=$target"
    # One line, tab-separated: no arg holds a tab.
    echo "args=$(IFS=$'\t'; echo "${args[*]}")"
    echo "hash=$hash"
  } >> "$GITHUB_OUTPUT"
}

# Asset $2 of tag v$3 or $3 of repo $1 into dir $4; prints its path, or nothing.
fetch() {
  local tag
  for tag in "v$3" "$3"; do
    if gh release download "$tag" -R "$1" -p "$2" -D "$4" --clobber 2>/dev/null; then
      echo "$4/$2"; return 0
    fi
  done
}

toolchain() {
  local installed v zip dir features
  installed=$("$GODOT" --headless --version)
  echo "Godot $installed at $GODOT"
  IFS=. read -r major minor _ <<< "$installed"
  IFS=. read -r fmajor fminor <<< "$GODOT_FLOOR"
  if ! [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]]; then
    echo "::error::$GODOT --version printed \"$installed\", not a Godot version"; exit 1
  fi
  if (( major * 1000 + minor < fmajor * 1000 + fminor )); then
    echo "::error::Godot $installed is too old: gdpackage runs on Godot $GODOT_FLOOR+"; exit 1
  fi

  v="$EXPORTER_VERSION"
  [ -n "$v" ] || v=$(gh release view -R "$EXPORT_REPO" --json tagName -q .tagName)
  v="${v#v}"
  # Kept with the dep cache, so a restored cache skips the download.
  dir="$(cache_root)/toolchains/gdpackage-export-$v"
  zip="$dir/gdpackage-export-$v.zip"
  if [ ! -f "$zip" ]; then
    mkdir -p "$dir"
    zip=$(fetch "$EXPORT_REPO" "gdpackage-export-$v.zip" "$v" "$dir")
    [ -n "$zip" ] || { echo "::error::no gdpackage-export-$v.zip on release $v of $EXPORT_REPO"; exit 1; }
  fi
  echo "toolchain $(basename "$zip")"

  rm -rf "$WS"
  mkdir -p "$WS"
  unzip -q "$zip" -d "$WS"
  if [ ! -f "$WS/$CLI" ]; then
    echo "::error::gdpackage-export $v has no ci/install_cli.gd; gather-deps needs 0.1.3 or newer (exporter-version)"; exit 1
  fi
  # The same header ReleaseRunner.project_godot writes for its workspaces.
  features=$(echo "$installed" | cut -d. -f1,2)
  printf 'config_version=5\n\n[application]\n\nconfig/name="PE CI"\nconfig/features=PackedStringArray("%s")\n' "$features" > "$WS/project.godot"
  # Builds the uid cache install_cli's preloads resolve through.
  "$GODOT" --headless --path "$WS" --import > "$RUNNER_TEMP/gather-deps-import.log" 2>&1 || true
}

install_deps() {
  local args=() log="$RUNNER_TEMP/gather-deps.log" status report
  IFS=$'\t' read -r -a args <<< "$ARGS"
  set +e
  "$GODOT" --headless --path "$WS" --script "res://$CLI" -- --project "$TARGET" "${args[@]}" 2>&1 | tee "$log"
  status=${PIPESTATUS[0]}
  set -e
  report=$(sed -n 's/^PE_INSTALL_OUTPUT //p' "$log" | tail -1)
  if [ -z "$report" ]; then
    echo "::error::install_cli.gd printed no report (exit $status); see the log above"
    exit 1
  fi
  echo "installed=$(jq -c '.installed' <<< "$report")" >> "$GITHUB_OUTPUT"
  if [ "$status" -ne 0 ]; then
    jq -r '.errors[]' <<< "$report" | while read -r e; do echo "::error::$e"; done
    exit "$status"
  fi
  jq -r '.warnings[]' <<< "$report" | while read -r w; do echo "::warning::$w"; done
}

case "${1:-}" in
  prepare) prepare ;;
  toolchain) toolchain ;;
  install) install_deps ;;
  *) echo "usage: gather.sh prepare|toolchain|install"; exit 2 ;;
esac
