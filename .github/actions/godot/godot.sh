#!/usr/bin/env bash
# Installs a godot-builds release on a Linux or macOS runner; the godot action and gather-deps run it
# from their own checkout of this repo, so both stay on the same revision.
#   godot.sh resolve <version>   writes version, bin and cache-key to $GITHUB_OUTPUT
#   godot.sh install <version>   downloads into ~/godot unless bin is already there (a cache hit)
# <version> is a godot-builds release name (4.6.3-stable, 4.8-beta1); a bare 4.7 means 4.7-stable.
# Linux keeps setup's layout and cache key (~/godot/godot, godot-<v>-linux), so the two share a
# cache. macOS runs the binary inside the .app, never through a symlink. Its zip is the runner's
# architecture (macos.arm64 / macos.x86_64, from 4.8-beta1) or else macos.universal (up to 4.7 and
# 4.8's dev snapshots): the release's asset list decides, not a version rule.
set -euo pipefail

mode="${1:-}"
version="${2:-}"
case "$version" in
  "") echo "::error::godot-version is empty"; exit 1 ;;
  *-*) ;;
  *) version="$version-stable" ;;
esac
IFS=. read -r major minor _ <<< "${version%%-*}"
if ! [[ "$major" =~ ^[0-9]+$ && "${minor:-}" =~ ^[0-9]+$ ]]; then
  echo "::error::godot-version \"$2\" isn't a Godot version"; exit 1
fi

dir="$HOME/godot"
case "$RUNNER_OS/$RUNNER_ARCH" in
  Linux/X64)
    asset="Godot_v${version}_linux.x86_64.zip"; member="Godot_v${version}_linux.x86_64"
    bin="$dir/godot"; key="godot-$version-linux" ;;
  Linux/ARM64)
    asset="Godot_v${version}_linux.arm64.zip"; member="Godot_v${version}_linux.arm64"
    bin="$dir/godot"; key="godot-$version-linux-arm64" ;;
  macOS/ARM64|macOS/X64)
    march=arm64; [ "$RUNNER_ARCH" = "X64" ] && march=x86_64
    asset=""; member="Godot.app" # asset: see pick_macos_asset
    bin="$dir/Godot.app/Contents/MacOS/Godot"; key="godot-$version-macos-$march" ;;
  *)
    echo "::error::no Godot install for $RUNNER_OS/$RUNNER_ARCH here: Linux and macOS runners only"; exit 1 ;;
esac

# GNU timeout is Linux's; a macOS runner may only have gtimeout, or neither.
run_limited() {
  local limit="$1"; shift
  if command -v timeout > /dev/null; then timeout --kill-after=10s "$limit" "$@"
  elif command -v gtimeout > /dev/null; then gtimeout --kill-after=10s "$limit" "$@"
  else "$@"; fi
}

# The macOS zip this release has: the runner's architecture, else universal.
pick_macos_asset() {
  local names candidate
  if ! names=$(run_limited 60s gh release view "$version" --repo godotengine/godot-builds --json assets -q '.assets[].name'); then
    echo "::error::Failed to list the assets of godotengine/godot-builds release $version"; exit 1
  fi
  for candidate in "Godot_v${version}_macos.${march}.zip" "Godot_v${version}_macos.universal.zip"; do
    if grep -qxF "$candidate" <<< "$names"; then
      asset="$candidate"; return 0
    fi
  done
  echo "::error::godot-builds $version has no macos.$march or macos.universal zip; its macOS assets: $(grep -E '_macos\.[^.]+\.zip$' <<< "$names" | grep -v _mono_ | tr '\n' ' ')"
  exit 1
}

check_version() {
  local installed expected
  installed=$(run_limited 30s "$bin" --headless --version)
  expected="${version/-/.}"
  case "$installed" in
    "$expected"|"$expected".*) echo "Godot $installed at $bin" ;;
    *) echo "::error::Godot reports $installed; expected $expected"; return 1 ;;
  esac
}

case "$mode" in
  resolve)
    {
      echo "version=$version"
      echo "bin=$bin"
      echo "cache-key=$key"
    } >> "$GITHUB_OUTPUT"
    ;;
  install)
    if [ -x "$bin" ]; then
      check_version
      exit 0
    fi
    [ "$RUNNER_OS" != "macOS" ] || pick_macos_asset
    echo "downloading $asset"
    tmp=$(mktemp -d "${RUNNER_TEMP:-/tmp}/godot-install.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    for attempt in 1 2 3; do
      if run_limited 300s gh release download "$version" \
        --repo godotengine/godot-builds --pattern "$asset" --dir "$tmp" --clobber; then
        break
      else
        status=$?
      fi
      if [ "$attempt" -eq 3 ]; then
        echo "::error::Failed to download $asset from godotengine/godot-builds at $version after 3 attempts (exit $status)"
        exit "$status"
      fi
      echo "::warning::Godot download attempt $attempt/3 failed (exit $status); retrying"
      sleep "$((attempt * 2))"
    done
    unzip -tq "$tmp/$asset"
    mkdir -p "$dir"
    if [ "$RUNNER_OS" = "macOS" ]; then
      # ditto keeps the bundle's symlinks and modes as the archive has them.
      rm -rf "$dir/Godot.app"
      ditto -x -k "$tmp/$asset" "$tmp/x"
      mv "$tmp/x/$member" "$dir/Godot.app"
    else
      unzip -q "$tmp/$asset" "$member" -d "$tmp"
      install -m 755 "$tmp/$member" "$bin"
    fi
    if [ ! -x "$bin" ]; then
      echo "::error::$asset has no executable at $bin"; exit 1
    fi
    check_version
    ;;
  *)
    echo "usage: godot.sh resolve|install <version>"; exit 2 ;;
esac
