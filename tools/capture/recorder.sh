#!/bin/bash
# recorder.sh <simulator udid> <sync folder> <video folder>: records when the UI test asks for it, samples memory and CPU.
U="$1"; D="$2"; V="$3"; mkdir -p "$V"; LAST=0
echo "epoch,recording,rss_kb,cpu_percent" > "$V/usage.csv"
while [ ! -f "$D/quit" ]; do
  if [ -f "$D/rec-want" ] && [ -z "$NAME" ]; then
    NAME=$(cat "$D/rec-want")
    if [ -n "$NAME" ]; then
      xcrun simctl io "$U" recordVideo --codec=h264 --force "$V/$NAME.mp4" 2> "$V/$NAME.rec.log" & PID=$!
      for i in $(seq 1 150); do grep -q "Recording started" "$V/$NAME.rec.log" && break; sleep 0.1; done
      touch "$D/rec-on-$NAME"
    fi
  fi
  if [ -n "$NAME" ] && [ ! -f "$D/rec-want" ]; then
    kill -INT $PID; wait $PID; rm -f "$D/rec-on-$NAME"; NAME=""
  fi
  NOW=$(date +%s)
  if [ $((NOW - LAST)) -ge 5 ]; then
    LAST=$NOW; P=$(ps -axo pid,rss,%cpu,comm | grep "LicketyFrogs.app/LicketyFrogs$" | head -1)
    [ -n "$P" ] && echo "$P" | awk -v t=$NOW -v n="$NAME" '{print t","n","$2","$3}' >> "$V/usage.csv"
  fi
  sleep 0.1
done
