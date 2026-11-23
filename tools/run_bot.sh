#!/bin/sh
# Runs a play-test bot against the real game with real rendering.
#   tools/run_bot.sh <bot script under res://tests> <output dir> [WIDTHxHEIGHT] [extra game args...]
# Needs a display; on a headless machine wrap it:  xvfb-run -a -s "-screen 0 1600x2900x24" tools/run_bot.sh ...
set -eu
GODOT="${GODOT:-godot}"
BOT="${1:?bot script name, e.g. bot_smoke.gd}"
OUT="${2:?output directory}"
RES="${3:-390x844}"
shift 3 2>/dev/null || shift $#
mkdir -p "$OUT"
OUT_ABS="$(cd "$OUT" && pwd)"
cd "$(dirname "$0")/.."
exec "$GODOT" --path . --audio-driver Dummy --fixed-fps 60 --resolution "$RES" -- \
	"--bot=res://tests/$BOT" "--shots=$OUT_ABS" "--save=user://bot_save.json" --fresh-save "$@"
