#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2025 Ethan Wilson
# https://github.com/WahahaYes/GdPlanningAI

# Install the Godot version pinned in global.json (headless use), or GODOT_VERSION when set
# (the compat smoke test's oldest supported version, e.g. 4.2), into DIR and print DIR, which
# then holds a `godot` executable. Verifies the download against the release's
# SHA512-SUMS.txt. Linux, macOS and Windows (Git Bash).
# Usage: [GODOT_VERSION=X.Y] scripts/install-godot.sh [DIR]   (default: $RUNNER_TEMP/godot or ./.godot-bin)
set -euo pipefail

cd "$(dirname "$0")/.."
version=${GODOT_VERSION:-$(make --no-print-directory godot-version)}
dir=${1:-${RUNNER_TEMP:-$PWD/.godot-bin}/godot}
mkdir -p "$dir"
dir=$(cd "$dir" && pwd)

# The SDK version in global.json always has a patch number; the first release of a minor has none.
[[ $version =~ ^([0-9]+\.[0-9]+)\.0$ ]] && version=${BASH_REMATCH[1]}
release="${version}-stable"
base="https://github.com/godotengine/godot-builds/releases/download/${release}"
case "$(uname -s)" in
Linux) asset="Godot_v${release}_linux.x86_64.zip" exe="Godot_v${release}_linux.x86_64" ;;
# One build per architecture since 4.8 (uname -m: arm64 or x86_64); older releases had a universal one.
Darwin) asset="Godot_v${release}_macos.$(uname -m).zip" exe="Godot.app/Contents/MacOS/Godot" ;;
*) asset="Godot_v${release}_win64.exe.zip" exe="Godot_v${release}_win64_console.exe" ;;
esac

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 -o "$tmp/$asset" "$base/$asset"
curl -fsSL --retry 3 -o "$tmp/SHA512-SUMS.txt" "$base/SHA512-SUMS.txt"
uv run --no-project python - "$tmp/$asset" "$tmp/SHA512-SUMS.txt" <<'PY'
import hashlib, sys

asset, sums = sys.argv[1:]
name = asset.replace("\\", "/").rsplit("/", 1)[-1]
want = next(l.split()[0] for l in open(sums) if l.split()[-1].lstrip("*") == name)
got = hashlib.sha512(open(asset, "rb").read()).hexdigest()
if got != want:
    sys.exit(f"{name}: sha512 mismatch")
print(f"{name}: OK", file=sys.stderr)
PY

uv run --no-project python -m zipfile -e "$tmp/$asset" "$dir/pkg"
chmod +x "$dir/pkg/$exe"
case "$(uname -s)" in
Darwin) ln -sf "$dir/pkg/$exe" "$dir/godot" ;;
Linux) ln -sf "$dir/pkg/$exe" "$dir/godot" ;;
*)
	# The plain exe, not the _console wrapper: the wrapper failed to start on the runner
	# (CreateProcess error 216). The Makefile redirects Godot's output to a log, which works
	# for the GUI-subsystem exe too.
	cp "$dir/pkg/Godot_v${release}_win64.exe" "$dir/godot.exe"
	;;
esac
echo "$dir"
