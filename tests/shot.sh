#!/bin/sh
# usage: SCENE=tent CAM=... LOOK=... OUT=/tmp/x.png tests/shot.sh
here="$(cd "$(dirname "$0")" && pwd)"
GAME=${GAME:-/home/claude/wf-game/decomp}
GODOT=${GODOT_X11:-/home/claude/godot/Godot_v3.5.3-stable_x11.64}
mkdir -p "$GAME/mods" && ln -sfn "$here/../source/mods/CampingSet" "$GAME/mods/CampingSet"
TESTS="$here" xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path "$GAME" --video-driver GLES2 --resolution 1280x720 -s "$here/r_scene.gd" 2>&1 | grep -E "^(saved|Parse|SCRIPT ERROR: .*(CampingSet|mods))|CampingSet" | head -20 
