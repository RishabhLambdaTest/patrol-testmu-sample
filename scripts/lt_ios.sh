#!/usr/bin/env bash
# Build Patrol iOS bundles, upload them to TestMu AI (LambdaTest) and start an
# XCUITest build on real iOS devices. Prints the build ID on stdout; all logs
# go to stderr.
#
# How it works:
#   1. `patrol build ios --release` with `emit_test_manifest: true` writes
#      ios/RunnerUITests/PatrolGeneratedTests.inc: one XCTest class per Dart
#      test file (PatrolGeneratedTests_<file>/test_<name>).
#   2. Runner.app -> lt/app.ipa, RunnerUITests-Runner.app -> lt/tests.ipa, with
#      the .inc copied inside RunnerUITests.xctest. TestMu AI reads it to run
#      every Dart test as its own session.
#   3. Both IPAs are uploaded (type=xcuit-ios) and the build is started with
#      POST /framework/v1/xcui/build. "only-testing" lists the generated classes.
#
# Usage:
#   scripts/lt_ios.sh [patrol build ios args...]
#   e.g. scripts/lt_ios.sh --target patrol_test/home_test.dart
#   `--flavor X` makes the script look in Release-X-iphoneos.
#
# Needs a Mac with Xcode and an Apple development signing setup (the IPAs are
# re-signed by TestMu AI, but Xcode must be able to build for a real device).
#
# Env (export, or KEY=VALUE lines in .env at the repo root):
#   LT_USERNAME, LT_ACCESS_KEY  required
#   LT_IOS_DEVICES              JSON array, default ["iPhone 16 Pro-18"]
#   LT_BUILD_NAME               default "Patrol Proverbial iOS"
#   LT_SKIP_BUILD=1             reuse the last build in build/ios_integ
#   LT_CUSTOM_ID                tag uploads as <id>-app / <id>-tests
#   LT_QUEUE_TIMEOUT / LT_IDLE_TIMEOUT   seconds, defaults 10800 / 150
#   LT_NETWORK                  true|false, network logs, default false
#   LT_NETWORK_PROFILE          throttling profile (needs LT_NETWORK=true), e.g. 3g-umts-good
#                               https://www.testmuai.com/support/docs/app-auto-network-throttling/
#   LT_TRIGGER_RETRIES          attempts to start the build, default 4 (the API
#                               can ask you to wait a few seconds right after upload)
#   LT_ALLOW_NO_MANIFEST=1      package without the .inc (NOT recommended: the
#                               whole suite then runs as one session)
set -uo pipefail   # no -e: we want to print API error bodies

die() { echo >&2 "Error: $*"; exit 1; }

cd "$(dirname "$0")/.." || exit 1
# shellcheck disable=SC1091
[ -f .env ] && set -a && . ./.env && set +a

: "${LT_USERNAME:?LT_USERNAME not set}"
: "${LT_ACCESS_KEY:?LT_ACCESS_KEY not set}"
LT_IOS_DEVICES="${LT_IOS_DEVICES:-[\"iPhone 16 Pro-18\"]}"
LT_BUILD_NAME="${LT_BUILD_NAME:-Patrol Proverbial iOS}"
LT_SKIP_BUILD="${LT_SKIP_BUILD:-0}"
LT_QUEUE_TIMEOUT="${LT_QUEUE_TIMEOUT:-10800}"
LT_IDLE_TIMEOUT="${LT_IDLE_TIMEOUT:-150}"
LT_CUSTOM_ID="${LT_CUSTOM_ID:-}"
LT_ALLOW_NO_MANIFEST="${LT_ALLOW_NO_MANIFEST:-0}"
LT_NETWORK="${LT_NETWORK:-false}"
LT_NETWORK_PROFILE="${LT_NETWORK_PROFILE:-}"
LT_NETWORK_THROTTLING="${LT_NETWORK_THROTTLING:-}"
LT_NETWORK_CONTROL="${LT_NETWORK_CONTROL:-false}"
LT_UPLOAD_HOST="${LT_UPLOAD_HOST:-https://manual-api.lambdatest.com}"
LT_API_HOST="${LT_API_HOST:-https://mobile-api.lambdatest.com}"
LT_TRIGGER_RETRIES="${LT_TRIGGER_RETRIES:-4}"
LT_TRIGGER_RETRY_DELAY="${LT_TRIGGER_RETRY_DELAY:-20}"
LT_UPLOAD_HOST="${LT_UPLOAD_HOST%/}"
LT_API_HOST="${LT_API_HOST%/}"

for bin in jq zip curl awk; do
  command -v "$bin" >/dev/null || die "$bin not found"
done

# Validate env before spending minutes on a build -------------------------
is_uint() { [[ "$1" =~ ^[0-9]+$ ]]; }
is_bool() { [ "$1" = true ] || [ "$1" = false ]; }
is_uint "$LT_QUEUE_TIMEOUT" || die "LT_QUEUE_TIMEOUT must be an integer (got '$LT_QUEUE_TIMEOUT')"
is_uint "$LT_IDLE_TIMEOUT" || die "LT_IDLE_TIMEOUT must be an integer (got '$LT_IDLE_TIMEOUT')"
is_uint "$LT_TRIGGER_RETRIES" && [ "$LT_TRIGGER_RETRIES" -ge 1 ] \
  || die "LT_TRIGGER_RETRIES must be an integer >= 1 (got '$LT_TRIGGER_RETRIES')"
is_uint "$LT_TRIGGER_RETRY_DELAY" || die "LT_TRIGGER_RETRY_DELAY must be an integer (got '$LT_TRIGGER_RETRY_DELAY')"
is_bool "$LT_NETWORK" || die "LT_NETWORK must be true or false (got '$LT_NETWORK')"
is_bool "$LT_NETWORK_CONTROL" || die "LT_NETWORK_CONTROL must be true or false (got '$LT_NETWORK_CONTROL')"
jq -e 'type == "array" and length > 0' <<<"$LT_IOS_DEVICES" >/dev/null 2>&1 \
  || die "LT_IOS_DEVICES must be a non-empty JSON array (got '$LT_IOS_DEVICES')"

# Throttling: JSON object passes through, anything else is a profile string.
throttling_json="null"
if [ -n "$LT_NETWORK_THROTTLING" ]; then
  case "$LT_NETWORK_THROTTLING" in
    \{*) throttling_json=$(jq -ce 'select(type == "object")' <<<"$LT_NETWORK_THROTTLING" 2>/dev/null) \
           || die "LT_NETWORK_THROTTLING is not a valid JSON object: $LT_NETWORK_THROTTLING" ;;
    *)   throttling_json=$(jq -cn --arg v "$LT_NETWORK_THROTTLING" '$v') ;;
  esac
fi
if { [ -n "$LT_NETWORK_PROFILE" ] || [ -n "$LT_NETWORK_THROTTLING" ]; } && [ "$LT_NETWORK" != true ]; then
  echo >&2 "Warning: network profile/throttling requires LT_NETWORK=true; it may not be applied."
fi
[ "$LT_UPLOAD_HOST" = https://manual-api.lambdatest.com ] && [ "$LT_API_HOST" = https://mobile-api.lambdatest.com ] \
  || echo >&2 "Using non-default hosts: upload=$LT_UPLOAD_HOST api=$LT_API_HOST"

# --flavor X  =>  Release-X-iphoneos
FLAVOR=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  case "${args[$i]}" in
    --flavor)
      FLAVOR="${args[$((i + 1))]:-}"
      [ -n "$FLAVOR" ] || die "--flavor requires a value" ;;
    --flavor=*) FLAVOR="${args[$i]#--flavor=}" ;;
  esac
done
config_dir="Release-iphoneos"
[ -n "$FLAVOR" ] && config_dir="Release-${FLAVOR}-iphoneos" && echo >&2 "Flavor: $FLAVOR"
products="build/ios_integ/Build/Products/${config_dir}"

# 1. Build (release, real-device) ------------------------------------------
if [ "$LT_SKIP_BUILD" = 1 ]; then
  echo >&2 "LT_SKIP_BUILD=1 — reusing $products"
else
  patrol build ios --release "$@" >&2 || die "patrol build ios failed"
fi

inc="ios/RunnerUITests/PatrolGeneratedTests.inc"
manifest="build/patrol/patrol_test_manifest.json"
[ -d "$products/Runner.app" ] || die "$products/Runner.app not found"
[ -d "$products/RunnerUITests-Runner.app" ] || die "$products/RunnerUITests-Runner.app not found"
if [ ! -f "$inc" ]; then
  if [ "$LT_ALLOW_NO_MANIFEST" = 1 ]; then
    echo >&2 "WARNING: $inc missing (LT_ALLOW_NO_MANIFEST=1). LambdaTest will fall back"
    echo >&2 "         to a single testInvocations() row; only-testing is omitted."
  else
    echo >&2 "Error: $inc missing — is 'patrol: emit_test_manifest: true' set in pubspec.yaml?"
    echo >&2 "       Without it LambdaTest cannot discover individual Dart tests and the run"
    echo >&2 "       reports a single testInvocations() row that still looks green."
    echo >&2 "       Set LT_ALLOW_NO_MANIFEST=1 to package anyway."
    exit 1
  fi
fi

# 2. Package --------------------------------------------------------------
# LambdaTest reads the discovery artifacts from inside the .xctest bundle to
# split the suite into one session per test. Ship both the .inc and the JSON
# manifest (when present) so the bundle works with either cluster behaviour.
# They are injected into the staging copy, not build/, and LambdaTest re-signs
# the apps, so breaking the local signature is fine.
rm -rf lt && mkdir -p lt/app/Payload lt/tests/Payload || die "cannot create lt/"
cp -R "$products/Runner.app" lt/app/Payload/ || die "copy Runner.app failed"
cp -R "$products/RunnerUITests-Runner.app" lt/tests/Payload/ || die "copy RunnerUITests-Runner.app failed"
xctest="lt/tests/Payload/RunnerUITests-Runner.app/PlugIns/RunnerUITests.xctest"
[ -d "$xctest" ] || die "$xctest not found in test runner bundle"
for f in "$inc" "$manifest"; do
  if [ -f "$f" ]; then
    cp "$f" "$xctest/" || die "failed to inject $f"
    echo >&2 "Injected $(basename "$f") into RunnerUITests.xctest"
  fi
done
(cd lt/app && zip -qr ../app.ipa Payload) || die "zip app.ipa failed"
(cd lt/tests && zip -qr ../tests.ipa Payload) || die "zip tests.ipa failed"
echo >&2 "Packaged lt/app.ipa and lt/tests.ipa"

# Only run Patrol's generated classes (guards against SDK ObjC test* methods).
only_testing="null"
if [ -f "$inc" ]; then
  only_testing=$(awk '/^@implementation /{print $2}' "$inc" | jq -R . | jq -sc .)
  [ "$only_testing" != "[]" ] || die "no @implementation classes found in $inc"
  echo >&2 "only-testing: $only_testing"
fi

# 3. Upload ---------------------------------------------------------------
# Ids come back already prefixed with lt:// — only add it if missing.
upload() {
  local file="$1" tag="$2" resp id
  local -a extra=()
  [ -n "$LT_CUSTOM_ID" ] && extra=(--form-string "custom_id=${LT_CUSTOM_ID}-${tag}")
  echo >&2 "Uploading $file to $LT_UPLOAD_HOST ..."
  resp=$(curl -sS --fail-with-body -u "$LT_USERNAME:$LT_ACCESS_KEY" \
    -X POST "$LT_UPLOAD_HOST/app/uploadFramework" \
    -F "appFile=@$file" --form-string "type=xcuit-ios" "${extra[@]+"${extra[@]}"}") || {
    echo >&2 "Error: upload of $file failed: $resp"; return 1; }
  id=$(jq -r '.app_id // .appId // .test_suite_id // .testSuiteId
              // .data.app_id // .data.appId // empty' <<<"$resp" 2>/dev/null)
  [ -n "$id" ] && [ "$id" != null ] || { echo >&2 "Error: no app_id in response: $resp"; return 1; }
  case "$id" in lt://*) ;; *) id="lt://$id" ;; esac
  echo "$id"
}
APP_ID=$(upload lt/app.ipa app) || exit 1
echo >&2 "Uploaded app:       $APP_ID"
TEST_SUITE_ID=$(upload lt/tests.ipa tests) || exit 1
echo >&2 "Uploaded testSuite: $TEST_SUITE_ID"
[ -n "$LT_CUSTOM_ID" ] && echo >&2 "custom_id:          ${LT_CUSTOM_ID}-app / ${LT_CUSTOM_ID}-tests"

# 4. Trigger XCUITest build ----------------------------------------------
# Optional keys are null here and stripped by the final with_entries filter.
payload=$(jq -n \
  --arg app "$APP_ID" --arg suite "$TEST_SUITE_ID" --arg build "$LT_BUILD_NAME" \
  --argjson device "$LT_IOS_DEVICES" --argjson only "$only_testing" \
  --argjson qt "$LT_QUEUE_TIMEOUT" --argjson it "$LT_IDLE_TIMEOUT" \
  --argjson network "$LT_NETWORK" --argjson nc "$LT_NETWORK_CONTROL" \
  --arg profile "$LT_NETWORK_PROFILE" --argjson throttling "$throttling_json" \
  '{app: $app, testSuite: $suite, device: $device, "only-testing": $only,
    build: $build, video: true, devicelog: true, network: $network,
    queueTimeout: $qt, idleTimeout: $it,
    networkControl: (if $nc then true else null end),
    networkProfile: (if $profile == "" then null else $profile end),
    networkThrottling: $throttling}
   | with_entries(select(.value != null))') || die "failed to build JSON payload"
echo >&2 "Payload: $payload"

build_id=""
for ((attempt = 1; attempt <= LT_TRIGGER_RETRIES; attempt++)); do
  resp=$(curl -sS --fail-with-body -u "$LT_USERNAME:$LT_ACCESS_KEY" \
    -X POST "$LT_API_HOST/framework/v1/xcui/build" \
    -H "Content-Type: application/json" --data-binary "$payload")
  echo >&2 "Response (attempt $attempt/$LT_TRIGGER_RETRIES): $resp"
  # buildId comes back as an array (["2902..."]); flatten it.
  build_id=$(jq -r '(.buildId // .build_id // .data.buildId // .data.build_id)
                    | if type == "array" then .[0] else . end // empty' <<<"$resp" 2>/dev/null)
  [ -n "$build_id" ] && [ "$build_id" != null ] && break
  build_id=""
  [ "$attempt" -lt "$LT_TRIGGER_RETRIES" ] && {
    echo >&2 "Build not scheduled yet; retrying in ${LT_TRIGGER_RETRY_DELAY}s ..."
    sleep "$LT_TRIGGER_RETRY_DELAY"
  }
done
[ -n "$build_id" ] || die "build was not scheduled after $LT_TRIGGER_RETRIES attempt(s)"
echo >&2 "Scheduled. Dashboard: https://appautomation.lambdatest.com/build"
echo "$build_id"
