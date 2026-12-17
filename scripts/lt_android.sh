#!/usr/bin/env bash
# Build Patrol Android APKs, upload to LambdaTest (TestMu AI) and start an
# Espresso build on real Android devices. Prints the LambdaTest build ID.
#
# Based on https://patrol.leancode.co/documentation/integrations/testmu-ai
# (LambdaTestPatrolJUnitRunner + app APK + instrumentation APK). Gotchas baked in:
#   - `patrol build android --release` fails (GeneratedPluginRegistrant can't
#     see the dev-dependency patrol plugin in release) -> build DEBUG.
#   - Never use the test manifest on Android: it double-runs MainActivityTest +
#     PatrolGeneratedTests and stalls on ports 8081/8082 -> --no-emit-test-manifest.
#   - Flutter debug APKs are ~150-170 MB (3 ABIs) and uploads can time out ->
#     strip to one ABI, zipalign and re-sign with the debug keystore.
#   - Upload type "espresso-android"; trigger /framework/v1/espresso/build.
#   - Upload API returns ids already prefixed with lt://; buildId is an array.
#
# All args are forwarded to `patrol build android` (e.g. -t patrol_test/x_test.dart).
#
# Env (or put them in .env at repo root):
#   LT_USERNAME, LT_ACCESS_KEY   required
#   LT_ANDROID_DEVICES           JSON array, default ["Galaxy S21 5G-12"]
#   LT_BUILD_NAME                default "Patrol Proverbial Android"
#   LT_UPLOAD_HOST               default https://manual-api.lambdatest.com
#   LT_API_HOST                  default https://mobile-api.lambdatest.com
#   LT_NETWORK                   true|false (network logs), default false
#   LT_NETWORK_CONTROL           true -> mid-test network control capability
#   LT_CUSTOM_ID                 tag uploads as <id>-app / <id>-tests
#   LT_UPLOAD_MEDIA              JSON array of lt://MEDIA ids pushed to the gallery (uploadMedia)
#   LT_SKIP_BUILD=1              reuse the last APKs
#   LT_SLIM_APK=0                upload the full multi-ABI APK
#   ABI                          ABI to keep when slimming, default arm64-v8a
#   LT_QUEUE_TIMEOUT / LT_IDLE_TIMEOUT (seconds), defaults 10800 / 150
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
[ -f .env ] && set -a && . ./.env && set +a

: "${LT_USERNAME:?LT_USERNAME not set}"
: "${LT_ACCESS_KEY:?LT_ACCESS_KEY not set}"
LT_ANDROID_DEVICES="${LT_ANDROID_DEVICES:-[\"Galaxy S21 5G-12\"]}"
LT_BUILD_NAME="${LT_BUILD_NAME:-Patrol Proverbial Android}"
LT_UPLOAD_HOST="${LT_UPLOAD_HOST:-https://manual-api.lambdatest.com}"
LT_API_HOST="${LT_API_HOST:-https://mobile-api.lambdatest.com}"
LT_NETWORK="${LT_NETWORK:-false}"
LT_NETWORK_CONTROL="${LT_NETWORK_CONTROL:-false}"
LT_CUSTOM_ID="${LT_CUSTOM_ID:-}"
LT_UPLOAD_MEDIA="${LT_UPLOAD_MEDIA:-[]}"
LT_SKIP_BUILD="${LT_SKIP_BUILD:-0}"
LT_SLIM_APK="${LT_SLIM_APK:-1}"
ABI="${ABI:-arm64-v8a}"
LT_QUEUE_TIMEOUT="${LT_QUEUE_TIMEOUT:-10800}"
LT_IDLE_TIMEOUT="${LT_IDLE_TIMEOUT:-150}"

for bin in jq curl zip; do
  command -v "$bin" >/dev/null || { echo >&2 "Error: $bin not found"; exit 1; }
done

APP_APK="build/app/outputs/apk/debug/app-debug.apk"
TEST_APK="build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk"

# 1. Build (debug, no manifest) -------------------------------------------
if [ "$LT_SKIP_BUILD" = 1 ]; then
  echo >&2 "LT_SKIP_BUILD=1 — reusing $APP_APK / $TEST_APK"
else
  patrol build android --debug --no-emit-test-manifest "$@" >&2 ||
    { echo >&2 "Error: patrol build android failed"; exit 1; }
fi
for f in "$APP_APK" "$TEST_APK"; do
  [ -f "$f" ] || { echo >&2 "Error: $f not found"; exit 1; }
done

# 2. Slim the app APK to a single ABI ----------------------------------------
UPLOAD_APK="$APP_APK"
if [ "$LT_SLIM_APK" = 1 ]; then
  sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
  BT="$(ls -d "$sdk/build-tools/"* 2>/dev/null | sort -V | tail -1)"
  KS="$HOME/.android/debug.keystore"
  if [ -z "$BT" ] || [ ! -f "$KS" ]; then
    echo >&2 "Warning: build-tools or debug keystore missing — uploading full APK"
  else
    SLIM="build/app/outputs/apk/debug/app-slim-$ABI.apk"
    cp "$APP_APK" "$SLIM.tmp"
    for drop in arm64-v8a armeabi-v7a x86 x86_64; do
      [ "$drop" != "$ABI" ] && { zip -q -d "$SLIM.tmp" "lib/$drop/*" >/dev/null 2>&1 || true; }
    done
    "$BT/zipalign" -f 4 "$SLIM.tmp" "$SLIM" && rm -f "$SLIM.tmp"
    "$BT/apksigner" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
      --ks-key-alias androiddebugkey "$SLIM" >&2 || { echo >&2 "Error: apksigner failed"; exit 1; }
    UPLOAD_APK="$SLIM"
    echo >&2 "Slim app APK ($ABI): $(du -h "$SLIM" | cut -f1)"
  fi
fi

# 3. Upload ---------------------------------------------------------------
upload() { # $1=file $2=custom-id suffix
  local resp id extra=()
  [ -n "$LT_CUSTOM_ID" ] && extra=(--form-string "custom_id=${LT_CUSTOM_ID}-$2")
  resp=$(curl -sS --fail-with-body -u "$LT_USERNAME:$LT_ACCESS_KEY" \
    -X POST "$LT_UPLOAD_HOST/app/uploadFramework" \
    -F "appFile=@$1" --form-string "type=espresso-android" ${extra[@]+"${extra[@]}"}) || {
    echo >&2 "Error: upload of $1 failed: $resp"; return 1; }
  id=$(echo "$resp" | jq -r '.app_id // .appId // .data.app_id // .data.appId // empty')
  [ -n "$id" ] || { echo >&2 "Error: no app_id in response: $resp"; return 1; }
  case "$id" in lt://*) ;; *) id="lt://$id" ;; esac
  echo "$id"
}
APP_ID=$(upload "$UPLOAD_APK" app) || exit 1
echo >&2 "Uploaded app:       $APP_ID"
TEST_SUITE_ID=$(upload "$TEST_APK" tests) || exit 1
echo >&2 "Uploaded testSuite: $TEST_SUITE_ID"

# 4. Trigger Espresso build (retry: LT may still be processing the upload) --
payload=$(jq -n \
  --arg app "$APP_ID" --arg suite "$TEST_SUITE_ID" --arg build "$LT_BUILD_NAME" \
  --argjson device "$LT_ANDROID_DEVICES" --argjson network "$LT_NETWORK" \
  --argjson nc "$LT_NETWORK_CONTROL" \
  --argjson media "$LT_UPLOAD_MEDIA" \
  --argjson qt "$LT_QUEUE_TIMEOUT" --argjson it "$LT_IDLE_TIMEOUT" \
  '{app: $app, testSuite: $suite, device: $device, build: $build,
    video: true, deviceLog: true, network: $network,
    queueTimeout: $qt, idleTimeout: $it}
   + (if $nc then {networkControl: true} else {} end)
   + (if ($media|length) > 0 then {uploadMedia: $media} else {} end)')
echo >&2 "Payload: $payload"

build_id=""
for attempt in 1 2 3 4; do
  resp=$(curl -sS -u "$LT_USERNAME:$LT_ACCESS_KEY" -H "Content-Type: application/json" \
    -X POST "$LT_API_HOST/framework/v1/espresso/build" -d "$payload") || resp=""
  build_id=$(echo "$resp" | jq -r '(.buildId // .build_id // .data.buildId // empty) | if type=="array" then .[0] else . end' 2>/dev/null)
  [ -n "$build_id" ] && break
  echo >&2 "Trigger attempt $attempt not scheduled: $(echo "$resp" | head -c 300)"
  sleep 20
done
[ -n "$build_id" ] || { echo >&2 "Error: build was not scheduled after 4 attempts"; exit 1; }
echo >&2 "Scheduled. Dashboard: https://appautomation.lambdatest.com/build"
echo "$build_id"
