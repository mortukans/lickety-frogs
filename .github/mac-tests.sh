#!/bin/bash
# R01 review captures on the owner's Mac mini. .github/mac-parts.txt: one line per part: <name> <device type> <UI tests...>
# Only simulators created here are used (by ID); they are deleted at the end, also on failure.
set -uo pipefail
cd "$(dirname "$0")/../app"
U=""; PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
  [ -n "$U" ] && { xcrun simctl shutdown "$U"; xcrun simctl delete "$U"; } > /dev/null 2>&1
  return 0
}
trap cleanup EXIT
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
mkdir -p "$RESULTS_DIR/build"
{ xcodebuild -version; sw_vers; echo "runtime $RT"; echo "commit $(git rev-parse HEAD)"; echo "app code tree $(git rev-parse HEAD:app/App)"; echo "owner's Mac mini, shared with other jobs"; } | tee "$RESULTS_DIR/build/machine.txt"
xcodegen generate || exit 1
XC=(-project LicketyFrogs.xcodeproj -scheme LicketyFrogs -configuration Debug -derivedDataPath "$DERIVED_DATA"
    -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO SWIFT_OPTIMIZATION_LEVEL=-O)
xcodebuild build-for-testing "${XC[@]}" -destination "id=$SIMULATOR_ID" 2>&1 | tee "$RESULTS_DIR/build/build.txt" || exit 1

FAILED=0
while read -r NAME DEVICE TESTS <&3; do
  [ -z "$NAME" ] && continue
  O="$RESULTS_DIR/$NAME"; mkdir -p "$O/shots" "$O/video" "$O/logs/crashes"; START="$O/logs/machine.txt"; cp "$RESULTS_DIR/build/machine.txt" "$START"
  U=$(xcrun simctl create "LF-R01-$NAME-$$" "com.apple.CoreSimulator.SimDeviceType.$DEVICE" "$RT") || { echo "error: no $DEVICE on $RT"; U=""; FAILED=1; continue; }
  echo "device $DEVICE" >> "$START"
  xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null
  xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100
  xcrun simctl spawn "$U" log stream --level info --style compact --predicate 'subsystem == "lv.licketyfrogs.app"' > "$O/logs/app.log" 2>&1 & L1=$!
  xcrun simctl spawn "$U" log stream --level default --style compact --predicate 'process == "LicketyFrogs" AND messageType >= 16' > "$O/logs/console-errors.log" 2>&1 & L2=$!
  bash ../tools/capture/recorder.sh "$U" "$O/shots" "$O/video" & R=$!
  PIDS=("$L1" "$L2" "$R")
  if [ "$TESTS" = "release" ]; then
    # R01-12: a Release build must ignore the test switches.
    kill "${PIDS[@]}" 2>/dev/null; touch "$O/shots/quit"; PIDS=()
    xcodebuild build "${XC[@]/Debug/Release}" -destination "id=$U" 2>&1 | tee "$O/logs/build-release.txt" | tail -3
    xcrun simctl delete "$U" > /dev/null 2>&1
    U=$(xcrun simctl create "LF-REL-$$" "com.apple.CoreSimulator.SimDeviceType.$DEVICE" "$RT"); xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null
    xcrun simctl install "$U" "$DERIVED_DATA/Build/Products/Release-iphonesimulator/LicketyFrogs.app" || FAILED=1
    xcrun simctl launch "$U" lv.licketyfrogs.app -preview -screen shop -level 200 -finished 50; sleep 9
    xcrun simctl io "$U" screenshot "$O/shots/release-with-switches.png"
    xcrun simctl shutdown "$U" > /dev/null 2>&1; xcrun simctl delete "$U" > /dev/null 2>&1; U=""; rm -f "$O/shots/quit"; continue
  fi
  if [ "$TESTS" = "hang" ]; then
    # The start while iOS's notification service does not answer (stopped on purpose, only in the simulator made here).
    kill "${PIDS[@]}" 2>/dev/null; touch "$O/shots/quit"; PIDS=()
    xcrun simctl install "$U" "$DERIVED_DATA/Build/Products/Debug-iphonesimulator/LicketyFrogs.app" || FAILED=1
    pids() { xcrun simctl spawn "$U" launchctl list | awk 'tolower($3) ~ /usernotif/ && $1 ~ /^[0-9]+$/ {print $1}'; }
    for K in normal frozen1 frozen2; do
      xcrun simctl terminate "$U" lv.licketyfrogs.app 2>/dev/null
      [ "$K" = frozen1 ] && for D in $(pids); do ps -o pid=,command= -p "$D" | tee -a "$O/logs/stopped.txt"; kill -STOP "$D"; done
      P=$(xcrun simctl launch "$U" lv.licketyfrogs.app | awk '{print $2}'); sleep 9
      sample "$P" 1 -file "$O/logs/hang-$K.txt" > /dev/null 2>&1
      xcrun simctl io "$U" screenshot "$O/shots/hang-$K.png" > /dev/null 2>&1
      echo "$K main thread in the notification service: $(sed -n '/com.apple.main-thread/,/^    [0-9]* Thread/p' "$O/logs/hang-$K.txt" | grep -c -iE 'UNUserNotification|removePending')" | tee -a "$O/shots/facts.txt"
    done
    for D in $(pids); do kill -CONT "$D"; done
    xcrun simctl shutdown "$U" > /dev/null 2>&1; xcrun simctl delete "$U" > /dev/null 2>&1; U=""; rm -f "$O/shots/quit"; continue
  fi
  # "-" = the unit tests, otherwise a list of UI tests.
  ONLY=(); for T in $TESTS; do case "$T" in -) ONLY+=("-only-testing:LicketyFrogsTests");; store) ONLY+=("-only-testing:LicketyFrogsStoreTests");; *) ONLY+=("-only-testing:LicketyFrogsUITests/$T");; esac; done
  LIMIT=1800; [ "$NAME" = store ] && LIMIT=180
  echo "== part $NAME $(date)"
  [ "$NAME" = store ] && xcodebuild test-without-building "${XC[@]}" -destination "id=$U" -parallel-testing-enabled NO \
    "-only-testing:LicketyFrogsStoreTests/StoreTests/testWarmUp" > "$O/logs/warm-up.txt" 2>&1
  # Stack samples of the app (simulator apps are plain Mac processes): what runs on the main thread, every millisecond.
  if [ "$NAME" = sample ]; then
    ( for k in 1 2 3; do
        for w in $(seq 1 600); do P=$(pgrep -n -f "$U.*LicketyFrogs.app/LicketyFrogs"); [ -n "$P" ] && break; sleep 0.2; done
        [ -n "$P" ] || exit; sleep 4; sample "$P" 7 1 -file "$O/logs/sample-$k.txt" > /dev/null 2>&1
        while kill -0 "$P" 2>/dev/null; do sleep 0.3; done
      done ) & PIDS+=("$!")
  fi
  TEST_RUNNER_SCREENSHOT_DIR="$O/shots" xcodebuild test-without-building "${XC[@]}" -destination "id=$U" -parallel-testing-enabled NO \
    -test-timeouts-enabled YES -default-test-execution-time-allowance $LIMIT -maximum-test-execution-time-allowance $LIMIT "${ONLY[@]}" 2>&1 | tee "$O/logs/ui-test.txt" || FAILED=1
  touch "$O/shots/quit"; wait "$R"; kill "$L1" "$L2" 2>/dev/null; PIDS=()
  xcrun simctl shutdown "$U" > /dev/null 2>&1; xcrun simctl delete "$U" > /dev/null 2>&1; U=""
  for f in "$O"/video/*.mp4; do
    [ -f "$f" ] || continue
    ffprobe -v error -select_streams v -show_entries packet=pts_time -of csv=p=0 "$f" | sort -n > "${f%.mp4}.frames.txt"
    ffmpeg -v error -y -i "$f" -vf scale=720:-2 -fps_mode passthrough -c:v libx264 -preset veryfast -crf 27 -pix_fmt yuv420p -movflags +faststart "$f.small.mp4" < /dev/null && mv "$f.small.mp4" "$f"
  done
  for f in ~/Library/Logs/DiagnosticReports/LicketyFrogs*.ips; do [ -f "$f" ] && [ "$f" -nt "$START" ] && cp "$f" "$O/logs/crashes/"; done
  [ -z "$(ls -A "$O/logs/crashes")" ] && echo "none during this part" > "$O/logs/crashes/none.txt"
  rm -f "$O"/shots/quit "$O"/shots/rec-want "$O"/shots/rec-on-*
  echo "== part $NAME done $(date): $(ls "$O/shots" | grep -c png) pictures, $(ls "$O/video" | grep -c mp4) videos"
done 3< ../.github/mac-parts.txt
exit $FAILED
