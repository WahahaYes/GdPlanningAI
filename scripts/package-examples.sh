#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2025 Ethan Wilson
# https://github.com/WahahaYes/GdPlanningAI

# Build GdPlanningAI-examples-X.Y.Z.zip: a Godot project that opens and runs as is, with
# examples/ and the release addon (package-addon.sh's archive, binaries checked there).
# project.godot is trimmed to the GdPlanningAI plugin and autoload: the dev-only addons
# it also enables (GUT, GdTimeMachine) are not shipped.
# Usage: scripts/package-examples.sh X.Y.Z [OUT_DIR]   (default OUT_DIR: .)
set -euo pipefail

ver=${1:?usage: scripts/package-examples.sh X.Y.Z [OUT_DIR]}
out=${2:-.}
cd "$(dirname "$0")/.."
mkdir -p "$out"
out=$(cd "$out" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
name="GdPlanningAI-examples-$ver"
zip() { uv run --no-project python -m zipfile "$@"; }

addon_zip=$(scripts/package-addon.sh "$ver" "$tmp" | tail -n 1)
zip -e "$addon_zip" "$tmp"
mv "$tmp/GdPlanningAI-$ver" "$tmp/$name"
git ls-files -z -- examples project.godot icon.svg icon.svg.import LICENSE.txt |
	tar --null -T - -c | tar -x -C "$tmp/$name"

project="$tmp/$name/project.godot"
sed -i -e '/^GdTimeMachineGracefulStop=/d' \
	-e 's#, "res://addons/GdTimeMachine/plugin.cfg"##; s#, "res://addons/gut/plugin.cfg"##' "$project"
if grep -qE 'GdTimeMachine|addons/gut' "$project"; then
	echo "project.godot still names a dev-only addon:" >&2
	grep -nE 'GdTimeMachine|addons/gut' "$project" >&2
	exit 1
fi

rm -f "$out/$name.zip"
(cd "$tmp" && zip -c "$out/$name.zip" "$name")
echo "$out/$name.zip"
