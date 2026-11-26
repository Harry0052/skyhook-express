#!/bin/sh
# Runs every automated check and stores the raw evidence in docs/evidence/.
#   tools/collect_evidence.sh                 (portrait game)
#   SIZES="844x390 640x360 932x430 1024x768" tools/collect_evidence.sh   (landscape game)
# Environment: GODOT (default: godot), SOAK_MINUTES (default: 20), SAFE (simulated notch insets top,bottom,left,right).
# Needs xvfb-run when there is no display. Exits non-zero if any check failed.
set -u
GODOT="${GODOT:-godot}"
SIZES="${SIZES:-390x844 360x640 430x932 768x1024}"
SOAK_MINUTES="${SOAK_MINUTES:-20}"
SAFE="${SAFE:-59,34,0,0}"
cd "$(dirname "$0")/.."
EV=docs/evidence
TMP="$(mktemp -d)"
rm -rf "$EV"
mkdir -p "$EV/screens"
FAILED=0
export GODOT
run_x() { if [ -n "${DISPLAY:-}" ]; then "$@"; else xvfb-run -a -s "-screen 0 2000x2900x24" "$@"; fi; }

{
	echo "Evidence collected: $(date -u '+%Y-%m-%d %H:%M UTC')"
	echo "Engine: $("$GODOT" --version)"
	echo "Renderer for play-tests: OpenGL Compatibility on Mesa llvmpipe (software), virtual display"
	echo "Simulated notch insets ($SAFE: top,bottom,left,right) applied to the $(echo $SIZES | cut -d' ' -f1) play-through"
} > "$EV/environment.txt"

"$GODOT" --headless --path . --import --audio-driver Dummy > "$TMP/import.log" 2>&1
grep -E "ERROR|Parse Error" "$TMP/import.log" > "$EV/import_errors.txt" || true

echo "== headless tests"
"$GODOT" --headless --path . --audio-driver Dummy --fixed-fps 60 --script res://tests/run_tests.gd > "$EV/test_log.txt" 2>&1
RC=$?
tail -3 "$EV/test_log.txt"
[ $RC -eq 0 ] || FAILED=1

FIRST=1
for RES in $SIZES; do
	echo "== play-test bot $RES"
	OUT="$TMP/bot_$RES"
	if [ $FIRST -eq 1 ]; then EXTRA="--safe=$SAFE"; else EXTRA=""; fi
	run_x tools/run_bot.sh bot_smoke.gd "$OUT" "$RES" $EXTRA > "$TMP/bot_$RES.log" 2>&1
	RC=$?
	grep -E "bot\] (PASS|FAIL)" "$TMP/bot_$RES.log" | tail -1
	grep -E "ERROR|leaked|Aborted" "$TMP/bot_$RES.log" | grep -v "V-Sync" > "$TMP/bot_$RES.err" || true
	[ $RC -eq 0 ] && [ ! -s "$TMP/bot_$RES.err" ] || { FAILED=1; cat "$TMP/bot_$RES.err"; }
	cp "$OUT/report.json" "$EV/bot_smoke_$RES.json" 2>/dev/null || FAILED=1
	if [ $FIRST -eq 1 ]; then cp "$OUT"/*.png "$EV/screens/" 2>/dev/null; FIRST=0; fi
done

echo "== play-test bot with larger text (smallest size)"
SMALL="$(echo $SIZES | cut -d' ' -f2)"
run_x tools/run_bot.sh bot_smoke.gd "$TMP/bot_large" "$SMALL" --large-text > "$TMP/bot_large.log" 2>&1 || FAILED=1
grep -E "bot\] (PASS|FAIL)" "$TMP/bot_large.log" | tail -1
cp "$TMP/bot_large/report.json" "$EV/bot_smoke_large_text.json" 2>/dev/null || FAILED=1

echo "== play-test bot with larger text on a notched phone (first size)"
NOTCHED="$(echo $SIZES | cut -d' ' -f1)"
run_x tools/run_bot.sh bot_smoke.gd "$TMP/bot_notch_large" "$NOTCHED" --large-text "--safe=$SAFE" > "$TMP/bot_notch_large.log" 2>&1 || FAILED=1
grep -E "bot\] (PASS|FAIL)" "$TMP/bot_notch_large.log" | tail -1
cp "$TMP/bot_notch_large/report.json" "$EV/bot_smoke_notch_large_text.json" 2>/dev/null || FAILED=1

echo "== soak ($SOAK_MINUTES min of game time, random input)"
HALF="$(echo $SIZES | cut -d' ' -f1 | awk -Fx '{printf "%dx%d", $1/2, $2/2}')"
run_x tools/run_bot.sh bot_soak.gd "$TMP/soak" "$HALF" "--soak-minutes=$SOAK_MINUTES" > "$TMP/soak.log" 2>&1 || FAILED=1
grep -E "bot\]" "$TMP/soak.log" | tail -6
cp "$TMP/soak/report.json" "$EV/soak.json" 2>/dev/null || FAILED=1
grep -E "ERROR|leaked|Aborted" "$TMP/soak.log" | grep -v "V-Sync" && FAILED=1

echo "== Android debug export"
mkdir -p build
: > build/.gdignore  # keep Godot from importing exported files as project assets
NAME="$(basename "$(pwd)")"
"$GODOT" --headless --path . --audio-driver Dummy --export-debug "Android" "build/$NAME-debug.apk" > "$TMP/android.log" 2>&1
{
	if [ -f "build/$NAME-debug.apk" ]; then
		echo "build/$NAME-debug.apk: $(stat -c%s "build/$NAME-debug.apk") bytes"
		apksigner verify --verbose "build/$NAME-debug.apk" 2>&1 | grep -E "Verifies|Verified using v[23]|signers"
		echo "native libraries:"; unzip -l "build/$NAME-debug.apk" | grep -E "lib/.*\.so" | awk '{print "  " $4 " (" $1 " bytes)"}'
		echo "data files packaged: $(unzip -l "build/$NAME-debug.apk" | grep -c "assets/data/")"
		echo "test/tool files packaged (must be 0): $(unzip -l "build/$NAME-debug.apk" | grep -cE "assets/(tests|tools|docs|kit/testing)/")"
	else
		echo "EXPORT FAILED"; tail -5 "$TMP/android.log"
	fi
} > "$EV/export_android.txt"
cat "$EV/export_android.txt"
grep -q "Verifies" "$EV/export_android.txt" || FAILED=1

echo "== Web export"
mkdir -p build/web
"$GODOT" --headless --path . --audio-driver Dummy --export-release "Web" build/web/index.html > "$TMP/web.log" 2>&1
{ [ -f build/web/index.wasm ] && ls build/web | tr '\n' ' ' && echo && echo "index.pck $(stat -c%s build/web/index.pck) bytes, index.wasm $(stat -c%s build/web/index.wasm) bytes" || echo "EXPORT FAILED"; } > "$EV/export_web.txt"
cat "$EV/export_web.txt"
grep -q "EXPORT FAILED" "$EV/export_web.txt" && FAILED=1

rm -rf "$TMP"
[ -s "$EV/import_errors.txt" ] && FAILED=1
[ -s "$EV/import_errors.txt" ] || rm -f "$EV/import_errors.txt"
echo "== overall: $([ $FAILED -eq 0 ] && echo ALL CHECKS PASSED || echo SOME CHECKS FAILED)" | tee -a "$EV/environment.txt"
exit $FAILED
