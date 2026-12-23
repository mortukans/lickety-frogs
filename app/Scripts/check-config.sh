#!/bin/sh
# Runs as a build phase. Stops a Release build (Archive) that still has placeholders or test ads in it.
# Usage: check-config.sh <Config.plist> <Info.plist>. CONFIGURATION is set by Xcode.
#
# Lickety Frogs: while the real AdMob ids are not in yet, project.yml sets the build setting ALLOW_TEST_ADS=YES for
# Release. Then every finding below is only a warning, so CI and TestFlight builds go through with Google's test ids.
# Before the App Store build: put the real ids in, set ALLOW_TEST_ADS to NO in project.yml (docs: D-001).
config="$1"
info="$2"
[ "$CONFIGURATION" = "Release" ] || exit 0
status=0
for file in "$config" "$info"; do
  if [ ! -f "$file" ]; then echo "error: $file not found"; status=1; fi
done
[ $status -eq 0 ] || exit $status

if [ "$ALLOW_TEST_ADS" = "YES" ]; then level="warning"; else level="error"; fi
problem() { echo "$level: $1"; [ "$level" = "error" ] && status=1; return 0; }

values() { sed -e 's/<!--.*-->//' "$1"; }
if values "$config" | grep -q "<string>REPLACE_ME"; then
  problem "Config.plist still has REPLACE_ME values"
fi
if values "$config" | grep -q "com.example"; then
  problem "ProductPrefix in Config.plist is still com.example.*"
fi
force=$(values "$config" | tr -d '\n\t ' | grep -c "<key>ForceTestAds</key><true/>")
if [ "$force" != "0" ]; then
  if [ "$ALLOW_TEST_ADS" = "YES" ]; then
    echo "warning: this build shows TEST ads. Fine for TestFlight, not for the App Store."
  else
    echo "error: ForceTestAds is on. Set it to false, or set ALLOW_TEST_ADS=YES for a TestFlight build."; status=1
  fi
fi
# R01-13: the two switches belong together. Real ads with ALLOW_TEST_ADS still on would let every other finding pass.
if [ "$force" = "0" ] && [ "$ALLOW_TEST_ADS" = "YES" ]; then
  echo "error: ForceTestAds is off but ALLOW_TEST_ADS is still YES. Set it to NO in project.yml for the App Store build."; status=1
fi
if values "$config" | grep -q "3940256099942544"; then
  problem "a Google test ID is in Config.plist"
fi
if values "$info" | grep -q "3940256099942544"; then
  problem "GADApplicationIdentifier is still Google's test app ID"
fi
exit $status
