#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 || -z "$1" || "$1" == -* ]]; then
  printf 'Usage: %s DEVICE_ID\n' "$0" >&2
  exit 2
fi

cd "$(dirname "$0")/.."
flutter="${FLUTTER:-flutter}"
adb="${ADB:-adb}"
aapt="${AAPT:-aapt}"
device="$1"
normal_package='io.github.arteiimis.venera'
test_package="${normal_package}.integrationtest"
target="${INTEGRATION_TEST_TARGET:-integration_test/performance_audit_test.dart}"
if [[ "$target" != integration_test/*_test.dart || ! -f "$target" ]]; then
  printf 'Target must be an existing integration_test/*_test.dart file.\n' >&2
  exit 2
fi
is_frames_target=false
if [[ "$target" == *performance_frames_test.dart ]]; then
  is_frames_target=true
fi

mkdir -p .dart_tool/performance-audit
run_dir="$(mktemp -d "$PWD/.dart_tool/performance-audit/run.XXXXXXXX")"
exec > >(tee -a "$run_dir/run.log") 2>&1
printf 'Device: %s\nArtifacts and log: %s\n' "$device" "$run_dir"

json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}
adb_prop() {
  "$adb" -s "$device" shell getprop "$1" 2>/dev/null | tr -d '\r\n' || true
}

commit="$(git rev-parse HEAD 2>/dev/null || true)"
pinned_flutter="$(
  sed -n 's/.*"flutter"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' .fvmrc 2>/dev/null | head -n 1
)"
device_model="$(adb_prop ro.product.model)"
{
  printf '{\n'
  printf '  "started_at": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '  "commit": "%s",\n' "$(json_escape "$commit")"
  printf '  "flutter_pinned": "%s",\n' "$(json_escape "$pinned_flutter")"
  printf '  "target": "%s",\n' "$(json_escape "$target")"
  printf '  "device": {\n'
  printf '    "serial": "%s",\n' "$(json_escape "$device")"
  printf '    "model": "%s",\n' "$(json_escape "$device_model")"
  printf '    "manufacturer": "%s",\n' "$(json_escape "$(adb_prop ro.product.manufacturer)")"
  printf '    "android": "%s"\n' "$(json_escape "$(adb_prop ro.build.version.release)")"
  printf '  }\n'
  printf '}\n'
} > "$run_dir/metadata.json"

normal_before="$("$adb" -s "$device" shell pm path "$normal_package")"
printf '%s\n' "$normal_before" > "$run_dir/normal-package-before.txt"

verify_normal_app() {
  local status=$? normal_after
  if ! normal_after="$("$adb" -s "$device" shell pm path "$normal_package")"; then
    printf 'Unable to verify the ordinary app installation after testing.\n' >&2
    exit 1
  fi
  printf '%s\n' "$normal_after" > "$run_dir/normal-package-after.txt"
  if [[ "$normal_before" != "$normal_after" ]]; then
    printf 'Ordinary app installation changed during testing.\n' >&2
    exit 1
  fi
  printf 'Ordinary app installation unchanged. Exit status: %s\n' "$status"
  exit "$status"
}
trap verify_normal_app EXIT

# drive captures the existing APK identity before building, then normally
# uninstalls that identity after testing. Prebuild and verify the isolated app,
# use a private APK copy, and disable runner cleanup as an additional safeguard.
export ORG_GRADLE_PROJECT_primeIntegrationTest=true
apk="$run_dir/performance-audit.apk"
if [[ -n "${INTEGRATION_TEST_APK:-}" ]]; then
  cp "$INTEGRATION_TEST_APK" "$apk"
else
  "$flutter" build apk --profile --no-pub --target "$target" \
    "--dart-define=PERF_COMMIT=$commit" \
    "--dart-define=PERF_FLUTTER=$pinned_flutter" \
    "--dart-define=PERF_DEVICE=$device_model"
  cp build/app/outputs/flutter-apk/app-profile.apk "$apk"
fi
"$aapt" dump badging "$apk" > "$run_dir/apk-badging.txt"
IFS= read -r package_line < "$run_dir/apk-badging.txt"
if [[ "$package_line" != "package: name='$test_package' "* ]]; then
  printf 'Refusing to run: APK does not have the isolated test package.\n' >&2
  exit 1
fi

export PERFORMANCE_AUDIT_OUTPUT_DIR="$run_dir"
if [[ "$is_frames_target" == true ]]; then
  "$adb" -s "$device" shell dumpsys gfxinfo "$test_package" reset \
    > "$run_dir/gfxinfo-reset.txt" 2>&1 || true
fi
drive_status=0
"$flutter" drive --profile --no-pub -d "$device" \
  --target "$target" \
  --driver tool/performance_audit_driver.dart \
  --use-application-binary "$apk" \
  --keep-app-running || drive_status=$?
if [[ "$is_frames_target" == true ]]; then
  "$adb" -s "$device" shell dumpsys gfxinfo "$test_package" framestats \
    > "$run_dir/gfxinfo-framestats.txt" 2>&1 || true
fi
if [[ "$drive_status" -ne 0 ]]; then
  exit "$drive_status"
fi
if [[ "$is_frames_target" == true ]]; then
  if ! grep -q '^WIN_PERF_DONE .*"ok":true' "$run_dir/run.log"; then
    printf 'The frames test did not report a complete WIN_PERF_DONE sample set. See %s\n' "$run_dir/run.log" >&2
    exit 1
  fi
  if ! grep -q '^WIN_PERF ' "$run_dir/run.log"; then
    printf 'No WIN_PERF samples were collected. See %s\n' "$run_dir/run.log" >&2
    exit 1
  fi
fi
