#!/bin/zsh

set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
device_id="${PLANBASE_DEVICE_ID:-${1:-}}"
xcode_device_id="${PLANBASE_XCODE_DEVICE_ID:-${2:-$device_id}}"
derived_root="${PLANBASE_DERIVED_DATA_PATH:-${TMPDIR:-/tmp}/PlanBaseCloudKitConvergence}"
probe_timeout="${PLANBASE_PROBE_TIMEOUT:-180}"
probe_kind="${PLANBASE_PROBE_KIND:-event}"
log_root="$(mktemp -d "${TMPDIR:-/tmp}/PlanBaseCloudKitProbe.XXXXXX")"

if [[ -z "$device_id" ]]; then
  print -u2 "usage: PLANBASE_DEVICE_ID=<devicectl-id> PLANBASE_XCODE_DEVICE_ID=<xcode-udid> $0"
  exit 64
fi

case "$probe_kind" in
  event|media|conflict|checklist|activity|progress|focus) ;;
  *)
    print -u2 "PLANBASE_PROBE_KIND must be event, media, conflict, checklist, activity, progress, or focus."
    exit 64
    ;;
esac

mac_app="$derived_root/Build/Products/Debug/PlanBase.app"
mac_binary="$mac_app/Contents/MacOS/PlanBase"
ios_app="$derived_root/Build/Products/Debug-iphoneos/PlanBase.app"
bundle_id="com.soraul2.easytask"
mac_pid=""
device_session_pid=""
token_mac="$(uuidgen)"
token_ios="$(uuidgen)"

cd "$repo_root"

stop_process() {
  local pid="${1:-}"
  local attempt
  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for attempt in {1..10}; do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.2
    done
    if kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
    wait "$pid" 2>/dev/null || true
  fi
}

cleanup_processes() {
  stop_process "$mac_pid"
  stop_process "$device_session_pid"
}

best_effort_marker_cleanup() {
  local token
  local cleanup_pid
  local cleanup_timeout="$probe_timeout"
  local cleanup_log

  if (( cleanup_timeout > 60 )); then
    cleanup_timeout=60
  fi

  [[ -x "$mac_binary" ]] || return 0
  print -u2 "Probe failed; removing diagnostic markers where possible."

  for token in "$token_mac" "$token_ios"; do
    cleanup_log="$log_root/mac-best-effort-cleanup-$token.log"
    NSUnbufferedIO=YES "$mac_binary" \
      --cloudkit-probe-kind "$probe_kind" \
      --cloudkit-probe-role cleanup \
      --cloudkit-probe-token "$token" \
      --cloudkit-probe-timeout "$cleanup_timeout" \
      --cloudkit-probe-wait-for-export \
      --cloudkit-probe-exit \
      >"$cleanup_log" 2>&1 &
    cleanup_pid=$!
    wait_for_success \
      "$cleanup_log" cleanup "$((cleanup_timeout + 10))" "$cleanup_pid" || true
    stop_process "$cleanup_pid"

    cleanup_log="$log_root/ios-best-effort-cleanup-$token.log"
    xcrun devicectl device process launch \
      --device "$device_id" \
      --terminate-existing \
      --console \
      --timeout "$((cleanup_timeout + 30))" \
      "$bundle_id" \
      --cloudkit-probe-kind "$probe_kind" \
      --cloudkit-probe-role cleanup \
      --cloudkit-probe-token "$token" \
      --cloudkit-probe-timeout "$cleanup_timeout" \
      --cloudkit-probe-wait-for-export \
      --cloudkit-probe-exit \
      >"$cleanup_log" 2>&1 &
    cleanup_pid=$!
    wait_for_success \
      "$cleanup_log" cleanup "$((cleanup_timeout + 10))" "$cleanup_pid" || true
    stop_process "$cleanup_pid"
  done
}

TRAPEXIT() {
  local exit_code=$?
  cleanup_processes
  if (( exit_code != 0 )); then
    best_effort_marker_cleanup
  fi
  return "$exit_code"
}

TRAPINT() {
  exit 130
}

TRAPTERM() {
  exit 143
}

wait_for_success() {
  local log_file="$1"
  local role="$2"
  local seconds="${3:-30}"
  local process_id="${4:-}"
  local elapsed=0
  local result_line=""

  while (( elapsed < seconds )); do
    result_line="$(grep -F 'PLANBASE_CKPROBE RESULT ' "$log_file" 2>/dev/null | tail -n 1 || true)"
    if [[ "$result_line" == *'"passed":true'* &&
          "$result_line" == *"\"role\":\"$role\""* ]]; then
      print "CloudKit $role passed."
      return 0
    fi
    if [[ "$result_line" == *'"passed":false'* &&
          "$result_line" == *"\"role\":\"$role\""* ]]; then
      print -u2 "CloudKit $role failed."
      return 1
    fi
    if [[ -n "$process_id" ]] && ! kill -0 "$process_id" 2>/dev/null; then
      wait "$process_id" 2>/dev/null || true
      print -u2 "CloudKit probe process exited before a $role result."
      return 1
    fi
    sleep 1
    (( elapsed += 1 ))
  done

  print -u2 "CloudKit probe timed out waiting for local $role result."
  return 1
}

start_mac_probe() {
  local role="$1"
  local token="$2"
  local log_file="$3"
  local variant="${4:-}"
  local probe_arguments=(
    --cloudkit-probe-kind "$probe_kind"
    --cloudkit-probe-role "$role"
    --cloudkit-probe-token "$token"
    --cloudkit-probe-timeout "$probe_timeout"
    --cloudkit-probe-wait-for-export
  )
  if [[ -n "$variant" ]]; then
    probe_arguments+=(--cloudkit-probe-variant "$variant")
  fi

  NSUnbufferedIO=YES "$mac_binary" "${probe_arguments[@]}" \
    >"$log_file" 2>&1 &
  mac_pid=$!
  wait_for_success "$log_file" "$role" "$((probe_timeout + 10))" "$mac_pid"
}

run_mac_reader() {
  local token="$1"
  local expectation="$2"

  NSUnbufferedIO=YES "$mac_binary" \
    --cloudkit-probe-kind "$probe_kind" \
    --cloudkit-probe-role reader \
    --cloudkit-probe-token "$token" \
    --cloudkit-probe-expect "$expectation" \
    --cloudkit-probe-timeout "$probe_timeout" \
    --cloudkit-probe-exit
}

start_device_probe() {
  local role="$1"
  local token="$2"
  local log_file="$3"
  local variant="${4:-}"
  local probe_arguments=(
    --cloudkit-probe-kind "$probe_kind"
    --cloudkit-probe-role "$role"
    --cloudkit-probe-token "$token"
    --cloudkit-probe-timeout "$probe_timeout"
    --cloudkit-probe-wait-for-export
  )
  if [[ -n "$variant" ]]; then
    probe_arguments+=(--cloudkit-probe-variant "$variant")
  fi

  xcrun devicectl device process launch \
    --device "$device_id" \
    --terminate-existing \
    --console \
    --timeout "$((probe_timeout + 60))" \
    "$bundle_id" \
    "${probe_arguments[@]}" \
    >"$log_file" 2>&1 &
  device_session_pid=$!
  wait_for_success \
    "$log_file" \
    "$role" \
    "$((probe_timeout + 10))" \
    "$device_session_pid"
}

run_device_reader() {
  local token="$1"
  local expectation="$2"

  xcrun devicectl device process launch \
    --device "$device_id" \
    --terminate-existing \
    --console \
    --timeout "$((probe_timeout + 60))" \
    "$bundle_id" \
    --cloudkit-probe-kind "$probe_kind" \
    --cloudkit-probe-role reader \
    --cloudkit-probe-token "$token" \
    --cloudkit-probe-expect "$expectation" \
    --cloudkit-probe-timeout "$probe_timeout" \
    --cloudkit-probe-exit
}

if [[ "${PLANBASE_SKIP_BUILD:-0}" != "1" ]]; then
  print "[1/5] Building signed macOS Debug app"
  xcodebuild -quiet \
    -project PlanBase.xcodeproj \
    -scheme PlanBase-macOS \
    -configuration Debug \
    -destination 'platform=macOS' \
    -derivedDataPath "$derived_root" \
    -allowProvisioningUpdates \
    build

  print "[2/5] Building signed iPhone Debug app"
  xcodebuild -quiet \
    -project PlanBase.xcodeproj \
    -scheme PlanBase-iOS \
    -configuration Debug \
    -destination "id=$xcode_device_id" \
    -derivedDataPath "$derived_root" \
    -allowProvisioningUpdates \
    build
fi

[[ -x "$mac_binary" ]] || { print -u2 "Missing macOS app: $mac_binary"; exit 66; }
[[ -d "$ios_app" ]] || { print -u2 "Missing iOS app: $ios_app"; exit 66; }

print "[3/5] Installing iPhone app"
xcrun devicectl device install app --device "$device_id" "$ios_app"
# Retain the generated markers for manual cleanup without echoing them to the console.
(umask 077; print "macOS=$token_mac iPhone=$token_ios" > "$log_root/cleanup-markers")
print "Probe kind=$probe_kind"

if [[ "$probe_kind" == "conflict" ]]; then
  print "[4/5] Writing deterministic conflict candidates"
  start_mac_probe writer "$token_mac" "$log_root/mac-older-writer.log" older
  start_device_probe writer "$token_mac" "$log_root/ios-newer-writer.log" newer
  sleep 5
  stop_process "$mac_pid"
  mac_pid=""
  stop_process "$device_session_pid"
  device_session_pid=""

  print "[5/5] Verifying identical winner and cleanup on both devices"
  run_mac_reader "$token_mac" present
  run_device_reader "$token_mac" present
  start_mac_probe cleanup "$token_mac" "$log_root/mac-conflict-cleanup.log"
  run_device_reader "$token_mac" absent
  stop_process "$mac_pid"
  mac_pid=""
else
  print "[4/5] Verifying macOS -> iPhone create and delete"
  start_mac_probe writer "$token_mac" "$log_root/mac-writer.log"
  run_device_reader "$token_mac" present
  stop_process "$mac_pid"
  mac_pid=""
  start_mac_probe cleanup "$token_mac" "$log_root/mac-cleanup.log"
  run_device_reader "$token_mac" absent
  stop_process "$mac_pid"
  mac_pid=""

  print "[5/5] Verifying iPhone -> macOS create and delete"
  start_device_probe writer "$token_ios" "$log_root/ios-writer.log"
  run_mac_reader "$token_ios" present
  stop_process "$device_session_pid"
  device_session_pid=""
  start_device_probe cleanup "$token_ios" "$log_root/ios-cleanup.log"
  run_mac_reader "$token_ios" absent
  stop_process "$device_session_pid"
  device_session_pid=""
fi

print "CloudKit $probe_kind probe passed."
print "Logs: $log_root"
