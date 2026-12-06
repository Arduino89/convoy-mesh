#!/usr/bin/env bash
set -euo pipefail
set +x
umask 077
private="${RUNNER_TEMP:?}/convoy-api35-probe"
mkdir "$private" probe-evidence
keypass=$(openssl rand -hex 20)
export keypass
trap 'rm -f -- "$private/key.p12" "$private/defines.json"' EXIT
keytool -genkeypair -storetype PKCS12 -keystore "$private/key.p12" \
  -storepass:env keypass -alias test-only -dname 'CN=Convoy synthetic upgrade' \
  -keyalg RSA -keysize 2048 -validity 1 >/dev/null 2>&1
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?}}
tools=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
package=com.example.convoy_mesh.outdoor

# Test runner only. Maven Central returned 429 via the plugin portal on the first attempt.
export GRADLE_USER_HOME="$private/gradle"
mkdir -p "$GRADLE_USER_HOME/init.d"
cat > "$GRADLE_USER_HOME/init.d/central-mirror.gradle" <<'GRADLE'
def centralMirror = { repositories ->
    repositories.maven {
        url = uri('https://maven-central.storage-download.googleapis.com/maven2')
    }
}
gradle.beforeSettings { settings ->
    centralMirror(settings.pluginManagement.repositories)
    settings.pluginManagement.repositories.gradlePluginPortal()
    centralMirror(settings.dependencyResolutionManagement.repositories)
    settings.gradle.beforeProject { project ->
        centralMirror(project.buildscript.repositories)
        if (settings.dependencyResolutionManagement.repositoriesMode.get().name() == 'PREFER_PROJECT') {
            centralMirror(project.repositories)
        }
    }
}
GRADLE

build() (
  local directory=$1 source=$2 version=$3 token=$4
  cd "$directory/ConvoyMeshApp"
  test "$(git rev-parse HEAD)" = "$source"
  export ORG_GRADLE_PROJECT_convoyOutdoorLab=true
  flutter pub get --enforce-lockfile
  local flags=()
  if [[ -n "$token" ]]; then
    jq -n --arg token "$token" '{CONVOY_DIAG_AUTO_CLOUD:true,
      CONVOY_POSTHOG_TEMPORARILY_DISABLED:false, CONVOY_DIAG_BETA_TOKEN:$token}' > "$private/defines.json"
    flags+=(--dart-define-from-file="$private/defines.json")
  else
    flags+=(--dart-define=CONVOY_POSTHOG_TEMPORARILY_DISABLED=true)
  fi
  # The host builds but never runs either application.
  flutter build apk --no-pub --debug \
    --dart-define=BUILD_COMMIT="$source" \
    --dart-define=CONVOY_APP_VERSION="0.7.7-outdoor+$version" \
    --dart-define=CONVOY_DEFAULT_OUTDOOR=true \
    --dart-define=CONVOY_WIFI_DIRECT_LAB_INTEGRATED=true \
    --dart-define=CONVOY_WIFI_DIRECT_POSITIONS=true "${flags[@]}"
  "$tools/apksigner" sign --ks "$private/key.p12" --ks-key-alias test-only \
    --ks-pass env:keypass --out "$private/$version.apk" build/app/outputs/flutter-apk/app-debug.apk
  "$tools/aapt" dump badging "$private/$version.apk" |
    awk -v expected="package: name='$package' versionCode='$version'" 'index($0, expected)==1 {seen=1} END {exit !seen}'
  "$tools/apksigner" verify --print-certs "$private/$version.apk" |
    awk '/Signer #1 certificate SHA-256 digest:/ {print $NF}' > "$private/$version.cert"
  grep -Eq '^[0-9a-f]{64}$' "$private/$version.cert"
  printf 'source=%s package=%s versionCode=%s sha256=%s certificate_sha256=%s\n' \
    "$source" "$package" "$version" "$(sha256sum "$private/$version.apk" | cut -d' ' -f1)" "$(cat "$private/$version.cert")"
)
# Random, unissued value with the production parser's token shape.
build probe-base c196f999fccd5e4f49fa4edab71505a5aad0b064 38 '' | tee probe-evidence/base.txt
build probe-candidate 3f11e72c23f607e52ee0c824463af0d07634bd19 39 "phc_$(openssl rand -hex 32)" | tee probe-evidence/candidate.txt
cmp "$private/38.cert" "$private/39.cert"
