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

started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
start_epoch="$(date -u +%s)"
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
platform_for_abi() {
  case "$1" in
    arm64-v8a) printf 'android-arm64' ;;
    armeabi-v7a) printf 'android-arm' ;;
    x86_64) printf 'android-x64' ;;
    *) return 1 ;;
  esac
}

commit="$(git rev-parse HEAD 2>/dev/null || true)"
commit_dirty=false
if [[ -n "$(git status --porcelain 2>/dev/null || true)" ]]; then
  commit_dirty=true
fi
pinned_flutter="$(
  sed -n 's/.*"flutter"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' .fvmrc 2>/dev/null | head -n 1
)"
device_model="$(adb_prop ro.product.model)"
device_abi="$(adb_prop ro.product.cpu.abi)"
if [[ -n "${TARGET_PLATFORM:-}" ]]; then
  target_platform="$TARGET_PLATFORM"
else
  if ! target_platform="$(platform_for_abi "$device_abi")"; then
    printf 'Device reports unsupported ABI %s; set TARGET_PLATFORM to android-arm, android-arm64 or android-x64.\n' "$device_abi" >&2
    exit 2
  fi
fi
case "$target_platform" in
  android-arm|android-arm64|android-x64) ;;
  *)
    printf 'TARGET_PLATFORM must be android-arm, android-arm64 or android-x64.\n' >&2
    exit 2
    ;;
esac

normal_before="$("$adb" -s "$device" shell pm path "$normal_package")"
printf '%s\n' "$normal_before" > "$run_dir/normal-package-before.txt"

reused_apk=false
apk_source=""
apk_sha256=""
java_home="${JAVA_HOME:-}"
java_version=""
if command -v java >/dev/null 2>&1; then
  java_version="$(java -version 2>&1 | sed -n '1p' || true)"
fi
pub_cache="${PUB_CACHE:-$HOME/.pub-cache}"
parallel_jobs="${CMAKE_BUILD_PARALLEL_LEVEL:-}"
cache_hooks_runner=false
[[ -d .dart_tool/hooks_runner ]] && cache_hooks_runner=true
cache_rhttp_build=false
[[ -d build/rhttp/build ]] && cache_rhttp_build=true
cache_gradle_caches=false
[[ -d "${GRADLE_USER_HOME:-$HOME/.gradle}/caches" ]] && cache_gradle_caches=true

write_metadata() {
  local status="$1" ended_at ended_epoch duration
  ended_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  ended_epoch="$(date -u +%s)"
  duration=$((ended_epoch - start_epoch))
  {
    printf '{\n'
    printf '  "started_at": "%s",\n' "$started_at"
    printf '  "ended_at": "%s",\n' "$ended_at"
    printf '  "duration_seconds": %s,\n' "$duration"
    printf '  "exit_status": %s,\n' "$status"
    printf '  "commit": "%s",\n' "$(json_escape "$commit")"
    printf '  "commit_dirty": %s,\n' "$commit_dirty"
    printf '  "flutter_pinned": "%s",\n' "$(json_escape "$pinned_flutter")"
    printf '  "target": "%s",\n' "$(json_escape "$target")"
    printf '  "target_platform": "%s",\n' "$(json_escape "$target_platform")"
    printf '  "reused_apk": %s,\n' "$reused_apk"
    printf '  "apk_sha256": "%s",\n' "$(json_escape "$apk_sha256")"
    printf '  "apk_source": "%s",\n' "$(json_escape "$apk_source")"
    printf '  "dart_defines": {\n'
    printf '    "PERF_COMMIT": "%s",\n' "$(json_escape "$commit")"
    printf '    "PERF_FLUTTER": "%s",\n' "$(json_escape "$pinned_flutter")"
    printf '    "PERF_DEVICE": "%s"\n' "$(json_escape "$device_model")"
    printf '  },\n'
    printf '  "cache_before_build": {\n'
    printf '    "hooks_runner": %s,\n' "$cache_hooks_runner"
    printf '    "rhttp_build": %s,\n' "$cache_rhttp_build"
    printf '    "gradle_caches": %s\n' "$cache_gradle_caches"
    printf '  },\n'
    printf '  "java_home": "%s",\n' "$(json_escape "$java_home")"
    printf '  "java_version": "%s",\n' "$(json_escape "$java_version")"
    printf '  "pub_cache": "%s",\n' "$(json_escape "$pub_cache")"
    printf '  "cmake_build_parallel_level": "%s",\n' "$(json_escape "$parallel_jobs")"
    printf '  "device": {\n'
    printf '    "serial": "%s",\n' "$(json_escape "$device")"
    printf '    "model": "%s",\n' "$(json_escape "$device_model")"
    printf '    "manufacturer": "%s",\n' "$(json_escape "$(adb_prop ro.product.manufacturer)")"
    printf '    "android": "%s",\n' "$(json_escape "$(adb_prop ro.build.version.release)")"
    printf '    "abi": "%s"\n' "$(json_escape "$device_abi")"
    printf '  }\n'
    printf '}\n'
  } > "$run_dir/metadata.json"
}

on_exit() {
  local status=$?
  trap - EXIT
  set +e
  write_metadata "$status"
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
trap on_exit EXIT

write_sidecar() {
  local file="$1"
  {
    printf 'commit=%s\n' "$commit"
    printf 'perf_commit=%s\n' "$commit"
    printf 'target_platform=%s\n' "$target_platform"
    printf 'target=%s\n' "$target"
    printf 'perf_flutter=%s\n' "$pinned_flutter"
    printf 'perf_device=%s\n' "$device_model"
  } > "$file"
}

sidecar_get() {
  sed -n "s/^$2=//p" "$1" | head -n 1
}

verify_sidecar() {
  local file="$1" key expected actual
  if [[ ! -f "$file" ]]; then
    printf 'Refusing to reuse APK without sidecar %s; omit INTEGRATION_TEST_APK to build it.\n' "$file" >&2
    exit 1
  fi
  for key in commit perf_commit target_platform target perf_flutter perf_device; do
    case "$key" in
      commit|perf_commit) expected="$commit" ;;
      target_platform) expected="$target_platform" ;;
      target) expected="$target" ;;
      perf_flutter) expected="$pinned_flutter" ;;
      perf_device) expected="$device_model" ;;
    esac
    actual="$(sidecar_get "$file" "$key")"
    if [[ "$actual" != "$expected" ]]; then
      printf 'Refusing reused APK: %s has %s=%q, expected %q.\n' "$file" "$key" "$actual" "$expected" >&2
      exit 1
    fi
  done
}

# drive captures the existing APK identity before building, then normally
# uninstalls that identity after testing. Prebuild and verify the isolated app,
# use a private APK copy, and disable runner cleanup as an additional safeguard.
export ORG_GRADLE_PROJECT_primeIntegrationTest=true
apk="$run_dir/performance-audit.apk"
if [[ -n "${INTEGRATION_TEST_APK:-}" ]]; then
  reused_apk=true
  apk_source="$INTEGRATION_TEST_APK"
  verify_sidecar "$INTEGRATION_TEST_APK.sidecar"
  cp "$INTEGRATION_TEST_APK" "$apk"
else
  "$flutter" build apk --profile --no-pub --target "$target" \
    --target-platform "$target_platform" \
    "--dart-define=PERF_COMMIT=$commit" \
    "--dart-define=PERF_FLUTTER=$pinned_flutter" \
    "--dart-define=PERF_DEVICE=$device_model"
  built_apk="$PWD/build/app/outputs/flutter-apk/app-profile.apk"
  apk_source="$built_apk"
  cp "$built_apk" "$apk"
  write_sidecar "$apk.sidecar"
  write_sidecar "$built_apk.sidecar"
fi
if command -v sha256sum >/dev/null 2>&1; then
  apk_sha256="$(sha256sum "$apk" | awk '{print $1}')"
else
  apk_sha256="$(shasum -a 256 "$apk" | awk '{print $1}')"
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
