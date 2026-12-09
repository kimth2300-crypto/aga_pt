#!/usr/bin/env bash
# 프로젝트 생성 → 시뮬레이터용 빌드 → 설치 → 한국어로 실행
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="com.taemac.fitnesscoach"
DEVICE="${DEVICE:-$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [^(]+' | sed 's/ *$//')}"
if [ -z "$DEVICE" ]; then
  echo "사용 가능한 iPhone 시뮬레이터가 없습니다. Xcode > Settings > Components 에서 iOS를 받으세요." >&2
  exit 1
fi
echo "▶ 시뮬레이터: $DEVICE"

xcodegen generate --quiet
xcodebuild -project FitnessCoach.xcodeproj -scheme FitnessCoach \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath build build -quiet

xcrun simctl boot "$DEVICE" 2>/dev/null || true
open -a Simulator
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/FitnessCoach.app
xcrun simctl launch booted "$BUNDLE_ID" -AppleLanguages "(ko)" -AppleLocale ko_KR
