#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="Bambu Companion"
PROJECT="BambuCompanion.xcodeproj"
SCHEME="BambuCompanion"
BUNDLE_ID="com.kookxiang.bambuCompanion"
# Keep local packaging aligned with CI by default. Set SIGNING_IDENTITY to a
# stable Apple Development identity for local testing, or a Developer ID
# Application identity for notarized distribution.
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
SIGNING_ARGUMENTS=(
  "CODE_SIGN_STYLE=Manual"
  "CODE_SIGN_IDENTITY=$SIGNING_IDENTITY"
)
if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  SIGNING_ARGUMENTS+=("DEVELOPMENT_TEAM=")
elif [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
  SIGNING_ARGUMENTS+=("DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM")
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_ROOT="$ROOT_DIR/.build"
DERIVED_DATA_DIR="$BUILD_ROOT/DerivedData"
ARCHIVE_PATH="$BUILD_ROOT/BambuCompanion.xcarchive"
APP_BUNDLE="$ARCHIVE_PATH/Products/Applications/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
SPARKLE_FRAMEWORK="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
RELEASE_DIR="$BUILD_ROOT/release"

PROJECT_FILE="$ROOT_DIR/$PROJECT/project.pbxproj"
MARKETING_VERSION="${MARKETING_VERSION:-$(awk -F ' = ' '/MARKETING_VERSION =/ { gsub(/;/, "", $2); print $2; exit }' "$PROJECT_FILE")}"
CURRENT_PROJECT_VERSION="${CURRENT_PROJECT_VERSION:-$(awk -F ' = ' '/CURRENT_PROJECT_VERSION =/ { gsub(/;/, "", $2); print $2; exit }' "$PROJECT_FILE")}"
ARCHIVE_NAME="BambuCompanion-${MARKETING_VERSION}-macOS.zip"
ZIP_PATH="$RELEASE_DIR/$ARCHIVE_NAME"

SIGNING_IDENTITY_NAME="$SIGNING_IDENTITY"
if [[ "$SIGNING_IDENTITY" =~ ^[[:xdigit:]]{40}$ ]]; then
  SIGNING_IDENTITY_NAME="$(
    security find-identity -p codesigning -v \
      | sed -n "s/.*$SIGNING_IDENTITY \"\([^\"]*\)\".*/\1/p" \
      | head -n 1
  )"
  if [[ -z "$SIGNING_IDENTITY_NAME" ]]; then
    echo "error: code-signing identity $SIGNING_IDENTITY was not found" >&2
    exit 1
  fi
fi

resign_sparkle_helpers() {
  if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    return
  fi

  local framework_version="$SPARKLE_FRAMEWORK/Versions/B"
  local codesign_arguments=(
    --force
    --sign "$SIGNING_IDENTITY"
    --options runtime
  )

  if [[ "$SIGNING_IDENTITY_NAME" == "Developer ID Application:"* ]]; then
    codesign_arguments+=(--timestamp)
  fi

  # Sparkle's binary distribution contains ad-hoc signed helpers. Xcode signs
  # the enclosing framework on copy but does not re-sign these nested items.
  # Sign inside-out as documented by Sparkle; Downloader is the only helper
  # whose existing entitlements must be preserved.
  codesign "${codesign_arguments[@]}" \
    "$framework_version/XPCServices/Installer.xpc"
  codesign "${codesign_arguments[@]}" \
    --preserve-metadata=entitlements \
    "$framework_version/XPCServices/Downloader.xpc"
  codesign "${codesign_arguments[@]}" \
    "$framework_version/Autoupdate"
  codesign "${codesign_arguments[@]}" \
    "$framework_version/Updater.app"
  codesign "${codesign_arguments[@]}" \
    "$SPARKLE_FRAMEWORK"
  codesign "${codesign_arguments[@]}" \
    --preserve-metadata=entitlements \
    "$APP_BUNDLE"
}

verify_developer_id_signature() {
  if [[ "$SIGNING_IDENTITY_NAME" != "Developer ID Application:"* ]]; then
    return
  fi

  local framework_version="$SPARKLE_FRAMEWORK/Versions/B"
  local signing_targets=(
    "$framework_version/XPCServices/Installer.xpc"
    "$framework_version/XPCServices/Downloader.xpc"
    "$framework_version/Autoupdate"
    "$framework_version/Updater.app"
    "$SPARKLE_FRAMEWORK"
    "$APP_BUNDLE"
  )
  local signing_target
  local signing_details

  for signing_target in "${signing_targets[@]}"; do
    signing_details="$(codesign -dvvv "$signing_target" 2>&1)"
    if [[ "$signing_details" != *"Authority=$SIGNING_IDENTITY_NAME"* ]]; then
      echo "error: $signing_target is not signed by $SIGNING_IDENTITY_NAME" >&2
      exit 1
    fi
    if [[ "$signing_details" != *"Timestamp="* ]]; then
      echo "error: $signing_target has no secure timestamp" >&2
      exit 1
    fi
  done
}

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

mkdir -p "$BUILD_ROOT"
if [[ -e "$ARCHIVE_PATH" ]]; then
  trash "$ARCHIVE_PATH"
fi

xcodebuild \
  -project "$ROOT_DIR/$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA_DIR" \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE_PATH" \
  MARKETING_VERSION="$MARKETING_VERSION" \
  CURRENT_PROJECT_VERSION="$CURRENT_PROJECT_VERSION" \
  "${SIGNING_ARGUMENTS[@]}" \
  archive

test -d "$APP_BUNDLE"
resign_sparkle_helpers
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
verify_developer_id_signature

mkdir -p "$RELEASE_DIR"
if [[ -e "$ZIP_PATH" ]]; then
  trash "$ZIP_PATH"
fi
ditto -c -k --keepParent --sequesterRsrc "$APP_BUNDLE" "$ZIP_PATH"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run|--run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --package|package|--archive|archive)
    printf 'Archive: %s\nPackage: %s\n' "$ARCHIVE_PATH" "$ZIP_PATH"
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--package|--archive|--verify]" >&2
    exit 2
    ;;
esac
