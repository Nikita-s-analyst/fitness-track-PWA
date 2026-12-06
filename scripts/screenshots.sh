#!/bin/bash
# Скриншоты реального приложения в симуляторе: запускаем с разными -screen и снимаем экран.
set -u
UDID="$1"
APP=$(find build/sim -path "*Debug-iphonesimulator/Trainer.app" -type d | head -1)
BUNDLE=com.nikita.trainer
mkdir -p shots
exec > >(tee screenshots.log) 2>&1

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl ui "$UDID" appearance dark || true
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"

shoot() {
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE" -uitest -demo "$@"
  sleep 6
  xcrun simctl io "$UDID" screenshot "shots/$name.png"
  echo "shot $name"
}

shoot 1-home -screen home
shoot 2-workout -screen workout
shoot 3-stats -screen stats
shoot 4-editor -screen editor
shoot 5-summary -screen summary
shoot 6-settings -screen settings
ls -la shots
