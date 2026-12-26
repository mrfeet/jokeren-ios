#!/bin/bash
# Captures the raw screens for the App Store in the simulator, in Dutch and English.
# Usage: AppStore/capture.sh <output folder>. SHOTS, DEVICES and LANGUAGES limit what is captured.
# Works on a temporary copy of the project and in its own simulators, which are deleted afterwards.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?output folder}"
RUNTIME="${RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-2}"
APP_ID=com.mrfeet.jokeren
TYPE=com.apple.CoreSimulator.SimDeviceType
WORK="$(mktemp -d)"
DERIVED="${DERIVED:-$WORK/dd}"
SIMS=()
cleanup() {
  for sim in ${SIMS[@]+"${SIMS[@]}"}; do xcrun simctl delete "$sim" || true; done
  rm -rf "$WORK"
}
trap cleanup EXIT

SHOTS="${SHOTS:-table goDown fits joker online setup rules win}"
DEVICES="${DEVICES:-iphone-6.3:iPhone-18-Pro iphone-6.9:iPhone-18-Pro-Max ipad-13:iPad-Pro-13-inch-M5-12GB}"

mkdir -p "$OUT"
APP="$DERIVED/Build/Products/Release-iphonesimulator/Jokeren.app"
# REUSE=1 with a fixed DERIVED folder skips building when nothing has changed.
if [ -z "${REUSE:-}" ]; then
rsync -a --exclude .git --exclude build --exclude DerivedData "$ROOT/" "$WORK/src/"
cp "$ROOT/AppStore/StoreShots.swift" "$WORK/src/Jokeren/"
cat > "$WORK/src/Jokeren/JokerenApp.swift" <<'SWIFT'
import SwiftUI

@main
struct JokerenApp: App {
    var body: some Scene {
        WindowGroup {
            Group {
                if let shot = StoreShot.asked { StoreShotView(shot: shot) } else { RootView() }
            }
            .preferredColorScheme(.dark)
            // No resize handle in the corner on the iPad.
            .persistentSystemOverlays(.hidden)
        }
    }
}
SWIFT
# Release, so that nothing meant for debugging is on screen.
xcodebuild build -quiet -project "$WORK/src/Jokeren.xcodeproj" -scheme Jokeren -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO
plutil -replace UIRequiresFullScreen -bool true "$APP/Info.plist"
fi

capture() { # simulator, name, language, locale
  local sim="$1" name="$2" lang="$3" shot back running
  # The date on the iPad follows the language of the system, which only changes after a restart.
  xcrun simctl bootstatus "$sim" -b > /dev/null
  xcrun simctl spawn "$sim" defaults write -g AppleLanguages -array "$lang"
  xcrun simctl spawn "$sim" defaults write -g AppleLocale "$4"
  xcrun simctl shutdown "$sim"
  xcrun simctl bootstatus "$sim" -b > /dev/null
  xcrun simctl status_bar "$sim" override --time 9:41 --batteryState discharging --batteryLevel 100 \
    --wifiBars 3 --cellularBars 4 --cellularMode active --operatorName ''
  xcrun simctl install "$sim" "$APP"
  # The first launch is slow; it also writes the loose cards.
  xcrun simctl launch "$sim" "$APP_ID" -shot art > /dev/null
  sleep 12
  if [ "$name-$lang" = iphone-6.3-nl ]; then
    mkdir -p "$OUT/art"
    cp "$(xcrun simctl get_app_container "$sim" "$APP_ID" data)"/Documents/*.png "$OUT/art/"
  fi
  for shot in $SHOTS; do
    back=classic; [ "$shot" = online ] && back=waves
    xcrun simctl launch --terminate-running-process "$sim" "$APP_ID" -shot "$shot" -language "$lang" \
      -cardBack "$back" > /dev/null
    sleep 5
    running="$(xcrun simctl spawn "$sim" launchctl list)"
    [[ "$running" == *"$APP_ID"* ]] || { echo "$name $lang $shot crashed" >&2; return 1; }
    xcrun simctl io "$sim" screenshot --type png "$OUT/$name-$lang-$shot.png" 2> /dev/null
  done
  xcrun simctl shutdown "$sim"
}

for language in ${LANGUAGES:-nl:nl_NL en:en_US}; do
  lang="${language%%:*}"
  jobs=()
  for device in $DEVICES; do
    sim="$(xcrun simctl create "Jokeren store ${device%%:*} $lang" "$TYPE.${device#*:}" "$RUNTIME")"
    SIMS+=("$sim")
    capture "$sim" "${device%%:*}" "$lang" "${language#*:}" &
    jobs+=($!)
  done
  for job in "${jobs[@]}"; do wait "$job"; done
done
