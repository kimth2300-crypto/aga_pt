#!/bin/bash
# 맥 앱 빌드 → 자체 점검(구동·기록 저장·재시작 후 복원) → 통과했을 때만 설치
#
# 서명: Xcode에 Apple ID가 연결돼 있으면 정식 서명(Apple Development)으로 빌드한다.
# ⚠️ 이 맥 전용(ad-hoc) 서명이면 macOS가 알림을 막는다(UNErrorDomain 1로 확인함).
# 팀을 직접 지정하려면: TEAM_ID=ABCDE12345 ./scripts/install-mac.sh
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM="${TEAM_ID:-}"
if [ -z "$TEAM" ]; then
  TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null \
    | grep -oE 'teamID = "?[A-Z0-9]{10}' | head -1 | grep -oE '[A-Z0-9]{10}$' || true)
fi

SIGN=()
if [ -n "$TEAM" ]; then
  SIGN=(CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_IDENTITY="Apple Development" -allowProvisioningUpdates)
  echo "== 서명: Apple Development (팀 $TEAM)"
else
  echo "== ⚠️ Xcode에 Apple ID가 없어 이 맥 전용 서명으로 빌드합니다 — 알림은 macOS가 막습니다."
fi

xcodegen generate --quiet
xcodebuild -project FitnessCoach.xcodeproj -scheme FitnessCoachMac -configuration Release \
  -destination "platform=macOS,arch=arm64" -derivedDataPath build/mac \
  ${SIGN[@]+"${SIGN[@]}"} build -quiet

APP="build/mac/Build/Products/Release/FitCoach.app"
codesign -dv "$APP" 2>&1 | grep -E "^(Authority|Signature|TeamIdentifier)=" | head -3 || true
REPORT="$(mktemp -t fitcoach-selftest)"

echo "== 자체 점검"
if ! "$APP/Contents/MacOS/FitCoach" --self-test "$REPORT"; then
  cat "$REPORT"
  echo "점검 실패 — 설치하지 않았습니다." >&2
  exit 1
fi
cat "$REPORT"
echo

DEST_DIR="/Applications"
[ -w "$DEST_DIR" ] || DEST_DIR="$HOME/Applications"
mkdir -p "$DEST_DIR"
DEST="$DEST_DIR/핏코치.app"
rm -rf "$DEST"
ditto "$APP" "$DEST"
echo "== 설치 완료: $DEST"
echo "기록 저장 위치: $HOME/Library/Application Support/FitCoach/FitCoach.store"
