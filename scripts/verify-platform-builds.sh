#!/bin/zsh

set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
derived_root="$(mktemp -d "${TMPDIR:-/tmp}/PlanBaseBuildVerification.XXXXXX")"

cleanup() {
  rm -rf -- "$derived_root"
}

verify_embedded_widget() {
  local widget_path="$1"
  local expected_bundle_identifier="$2"
  local bundle_contents="$widget_path"

  if [[ ! -d "$widget_path" ]]; then
    print -u2 "Missing embedded widget: $widget_path"
    exit 1
  fi

  if [[ -d "$widget_path/Contents" ]]; then
    bundle_contents="$widget_path/Contents"
  fi

  local info_plist="$bundle_contents/Info.plist"
  if [[ ! -f "$info_plist" ]]; then
    print -u2 "Missing embedded widget Info.plist: $info_plist"
    exit 1
  fi

  local actual_bundle_identifier
  actual_bundle_identifier="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleIdentifier" \
    "$info_plist" 2>/dev/null || true)"
  if [[ "$actual_bundle_identifier" != "$expected_bundle_identifier" ]]; then
    print -u2 \
      "Unexpected embedded widget bundle ID: $actual_bundle_identifier (expected $expected_bundle_identifier)"
    exit 1
  fi

  local executable_name
  executable_name="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleExecutable" \
    "$info_plist" 2>/dev/null || true)"
  local executable_path="$widget_path/$executable_name"
  if [[ -d "$bundle_contents/MacOS" ]]; then
    executable_path="$bundle_contents/MacOS/$executable_name"
  fi
  if [[ -z "$executable_name" || ! -f "$executable_path" ]]; then
    print -u2 "Missing embedded widget executable: $executable_path"
    exit 1
  fi
}

verify_embedded_watch_app() {
  local watch_app_path="$1"

  if [[ ! -d "$watch_app_path" ]]; then
    print -u2 "Missing embedded Watch app: $watch_app_path"
    exit 1
  fi

  local info_plist="$watch_app_path/Info.plist"
  local bundle_identifier
  bundle_identifier="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleIdentifier" \
    "$info_plist" 2>/dev/null || true)"
  if [[ "$bundle_identifier" != "com.soraul2.easytask.watchkitapp" ]]; then
    print -u2 "Unexpected Watch app bundle ID: $bundle_identifier"
    exit 1
  fi

  local companion_identifier
  companion_identifier="$(/usr/libexec/PlistBuddy \
    -c "Print :WKCompanionAppBundleIdentifier" \
    "$info_plist" 2>/dev/null || true)"
  if [[ "$companion_identifier" != "com.soraul2.easytask" ]]; then
    print -u2 "Unexpected Watch companion bundle ID: $companion_identifier"
    exit 1
  fi

  local watch_application
  watch_application="$(/usr/libexec/PlistBuddy \
    -c "Print :WKApplication" \
    "$info_plist" 2>/dev/null || true)"
  if [[ "$watch_application" != "true" ]]; then
    print -u2 "Missing WKApplication=true in Watch app: $info_plist"
    exit 1
  fi

  local executable_name
  executable_name="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleExecutable" \
    "$info_plist" 2>/dev/null || true)"
  if [[ -z "$executable_name" || ! -f "$watch_app_path/$executable_name" ]]; then
    print -u2 "Missing Watch app executable: $watch_app_path/$executable_name"
    exit 1
  fi
}

verify_privacy_manifest() {
  local bundle_path="$1"
  local bundle_contents="$bundle_path"

  if [[ -d "$bundle_path/Contents" ]]; then
    bundle_contents="$bundle_path/Contents/Resources"
  fi

  local manifest_path="$bundle_contents/PrivacyInfo.xcprivacy"
  if [[ ! -f "$manifest_path" ]]; then
    print -u2 "Missing privacy manifest: $manifest_path"
    exit 1
  fi
  plutil -lint "$manifest_path" >/dev/null
}

trap cleanup EXIT

cd "$repo_root"
unset SDKROOT

if ! xcrun simctl list runtimes available | grep -q "watchOS"; then
  print -u2 \
    "A watchOS Simulator runtime is required. Install the matching runtime in Xcode > Settings > Components."
  exit 1
fi

git diff --check
print "Offline stability runner checks"
python3 -B scripts/tests/test_verify_stability.py
python3 -B scripts/tests/test_verify_date_runtime_symbols.py
print "SwiftPM Debug and Release (shared/Tests)"
mac_sdk="$(xcrun --sdk macosx --show-sdk-path)"
SDKROOT="$mac_sdk" swift test --scratch-path "$derived_root/SwiftPM"
SDKROOT="$mac_sdk" swift test --scratch-path "$derived_root/SwiftPM" -c release

for configuration in Debug Release; do
  print "iOS + embedded Watch, widgets and privacy manifests ($configuration)"
  xcodebuild -quiet \
    -project PlanBase.xcodeproj \
    -scheme PlanBase-iOS \
    -configuration "$configuration" \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$derived_root/iOS-$configuration" \
    CODE_SIGNING_ALLOWED=NO \
    build

  ios_widget_path="$derived_root/iOS-$configuration/Build/Products/$configuration-iphonesimulator/PlanBase.app/PlugIns/PlanBaseWidgetExtension.appex"
  verify_embedded_widget "$ios_widget_path" "com.soraul2.easytask.widget"
  verify_privacy_manifest "$derived_root/iOS-$configuration/Build/Products/$configuration-iphonesimulator/PlanBase.app"
  verify_privacy_manifest "$ios_widget_path"

  watch_app_path="$derived_root/iOS-$configuration/Build/Products/$configuration-iphonesimulator/PlanBase.app/Watch/PlanBaseWatch.app"
  watch_widget_path="$watch_app_path/PlugIns/PlanBaseWatchWidgetExtension.appex"
  verify_embedded_watch_app "$watch_app_path"
  verify_embedded_widget \
    "$watch_widget_path" \
    "com.soraul2.easytask.watchkitapp.widget"
  verify_privacy_manifest "$watch_app_path"
  verify_privacy_manifest "$watch_widget_path"
  python3 -B scripts/verify-date-runtime-symbols.py \
    "$derived_root/iOS-$configuration/Build/Products/$configuration-iphonesimulator/PlanBase.app"

  print "Standalone Watch scheme + complication and privacy manifests ($configuration)"
  xcodebuild -quiet \
    -project PlanBase.xcodeproj \
    -scheme PlanBase-watchOS \
    -configuration "$configuration" \
    -destination "generic/platform=watchOS Simulator" \
    -derivedDataPath "$derived_root/watchOS-$configuration" \
    CODE_SIGNING_ALLOWED=NO \
    build

  standalone_watch="$derived_root/watchOS-$configuration/Build/Products/$configuration-watchsimulator/PlanBaseWatch.app"
  standalone_widget="$standalone_watch/PlugIns/PlanBaseWatchWidgetExtension.appex"
  verify_embedded_watch_app "$standalone_watch"
  verify_embedded_widget "$standalone_widget" "com.soraul2.easytask.watchkitapp.widget"
  verify_privacy_manifest "$standalone_watch"
  verify_privacy_manifest "$standalone_widget"
  python3 -B scripts/verify-date-runtime-symbols.py "$standalone_watch"

  print "macOS + widget and privacy manifests ($configuration)"
  xcodebuild -quiet \
    -project PlanBase.xcodeproj \
    -scheme PlanBase-macOS \
    -configuration "$configuration" \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$derived_root/macOS-$configuration" \
    CODE_SIGNING_ALLOWED=NO \
    build

  macos_app_path="$derived_root/macOS-$configuration/Build/Products/$configuration/PlanBase.app"
  macos_widget_path="$macos_app_path/Contents/PlugIns/PlanBaseWidgetExtension.appex"
  macos_widget_bundle_identifier="com.soraul2.easytask.widget"
  if [[ "$configuration" == "Debug" ]]; then
    macos_widget_bundle_identifier="com.soraul2.easytask.macos.widget"
  fi
  verify_embedded_widget "$macos_widget_path" "$macos_widget_bundle_identifier"
  verify_privacy_manifest "$macos_app_path"
  verify_privacy_manifest "$macos_widget_path"
  python3 -B scripts/verify-date-runtime-symbols.py "$macos_app_path"
  # Check the widget against every architecture in the Mac app, including
  # configurations that would otherwise pick only the build host's CPU.
  macos_archs="$(xcrun lipo -archs "$macos_app_path/Contents/MacOS/PlanBase")"
  for macos_arch in ${=macos_archs}; do
    if ! xcrun lipo "$macos_widget_path/Contents/MacOS/PlanBaseWidgetExtension" -verify_arch "$macos_arch"; then
      print -u2 "Missing Mac widget architecture $macos_arch ($configuration)"
      exit 1
    fi
  done
  print "Verified Mac app and widget architectures ($configuration) $macos_archs"
done
print "Platform builds and shared tests passed. For simulator, desktop and workload tests, see scripts/verify-stability.py --help."
