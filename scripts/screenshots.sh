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
  sleep 9
  xcrun simctl io "$UDID" screenshot "shots/$name.png"
  echo "shot $name"
}

shoot 1-home -screen home
shoot 2-detail -screen detail
shoot 3-history -screen history
shoot 4-workout -screen workout
shoot 5-editor -screen editor
shoot 6-summary -screen summary
shoot 7-profile -screen profile
shoot 8-weight -screen metric
shoot 9-bodyfat -screen bodyfat
shoot 10-measure -screen measure
shoot 11-settings -screen settings
shoot 12-search -screen search
shoot 13-replace -screen replace
shoot 14-change -screen change
shoot 15-history -screen history
shoot 16-edit -screen edit
shoot 17-tonnage -screen tonnage
ls -la shots
