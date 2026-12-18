#!/bin/sh
# usage: tests/run.sh [t_logic.gd]   (needs a decompiled game, see README)
here="$(cd "$(dirname "$0")" && pwd)"
GAME=${GAME:-/home/claude/wf-game/decomp}
GODOT=${GODOT_HEADLESS:-/home/claude/godot/Godot_v3.5.3-stable_linux_headless.64}
mkdir -p "$GAME/mods" && ln -sfn "$here/../source/mods/CampingSet" "$GAME/mods/CampingSet"
TESTS="$here" "$GODOT" --path "$GAME" -s "$here/${1:-t_logic.gd}" 2>&1 | grep -vE "active_zone|LOBBY_TYPE_PUBLIC|view_distance" | grep -E "^(FAIL|logic|Parse)|SCRIPT ERROR|Invalid|CampingSet\]" | head -40
