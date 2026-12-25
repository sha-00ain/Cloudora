#!/usr/bin/env bash
# Generates the android/ or windows/ runner project with `flutter create`
# and applies Cloudora's overlay. The generated folders are NOT committed
# (see .gitignore and docs/RELEASE.md): Flutter owns that boilerplate, and
# regenerating it in CI keeps it in step with the pinned Flutter version.
#
# usage: scripts/ci/generate_platforms.sh android|windows
#
# Prerequisite: the native TDLib build for the platform already exists in
# native/out/<platform>/ (see scripts/native/).
set -euo pipefail

PLATFORM="${1:-}"
case "$PLATFORM" in
  android|windows) ;;
  *) echo "usage: $0 android|windows" >&2; exit 2 ;;
esac

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

fail() { echo "::error::$*" >&2; exit 1; }

# Edition (docs/EDITIONS.md). Each edition gets its own id/name so both can be
# installed together.
EDITION="${CLOUDORA_EDITION:-drive}"
case "$EDITION" in
  drive) APPLICATION_ID="com.cloudora.drive"; LABEL="Cloudora Drive" ;;
  full) APPLICATION_ID="com.cloudora.app"; LABEL="Cloudora" ;;
  *) fail "Unknown CLOUDORA_EDITION '$EDITION' (use drive or full)." ;;
esac

# Code package / namespace (the Kotlin sources live here). It stays the same
# for every edition; only the installed application id differs.
APP_ID="com.cloudora.app"
CREATED_ID="com.cloudora.cloudora" # what `flutter create --org com.cloudora` yields

# ---- native prerequisites --------------------------------------------------
if [ "$PLATFORM" = "android" ]; then
  NATIVE_LIB="native/out/android/arm64-v8a/libtdjson.so"
  [ -f "$NATIVE_LIB" ] || fail "$NATIVE_LIB is missing. Run scripts/native/build_tdlib_android.sh first."
else
  [ -f "native/out/windows-x64/tdjson.dll" ] \
    || fail "native/out/windows-x64/tdjson.dll is missing. Run scripts/native/build_tdlib_windows.ps1 first."
fi

# ---- run flutter create without touching our sources --------------------------
BACKUP="$(mktemp -d)"
trap 'rm -rf "$BACKUP"' EXIT
cp -R lib test pubspec.yaml analysis_options.yaml l10n.yaml "$BACKUP"/

flutter create --project-name cloudora --org com.cloudora \
  --platforms "$PLATFORM" --no-pub .

# Restore our files (flutter create may add template samples or rewrite some).
rm -rf lib test
cp -R "$BACKUP/lib" lib
cp -R "$BACKUP/test" test
cp "$BACKUP/pubspec.yaml" pubspec.yaml
cp "$BACKUP/analysis_options.yaml" analysis_options.yaml
cp "$BACKUP/l10n.yaml" l10n.yaml
rm -f test/widget_test.dart

# ---- Android overlay ------------------------------------------------------------
if [ "$PLATFORM" = "android" ]; then
  MANIFEST="android/app/src/main/AndroidManifest.xml"
  [ -f "$MANIFEST" ] || fail "$MANIFEST not generated."

  # Application ID / namespace / package declaration.
  grep -rl "$CREATED_ID" android | while read -r f; do
    sed -i "s/$CREATED_ID/$APP_ID/g" "$f"
  done
  KOTLIN_DIR="android/app/src/main/kotlin/com/cloudora"
  if [ -d "$KOTLIN_DIR/cloudora" ] && [ ! -d "$KOTLIN_DIR/app" ]; then
    mv "$KOTLIN_DIR/cloudora" "$KOTLIN_DIR/app"
  fi

  # Internet permission (release manifests do not get it from the template),
  # no cloud/device backups of app data (TDLib database, secure-storage blob),
  # and the display name.
  if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
    sed -i 's#<application#<uses-permission android:name="android.permission.INTERNET" />\n    <application\n        android:allowBackup="false"#' "$MANIFEST"
  fi
  sed -i "s#android:label=\"cloudora\"#android:label=\"$LABEL\"#" "$MANIFEST"

  # Auto-backup reads photos and videos (runtime permission, asked on demand).
  if ! grep -q 'android.permission.READ_MEDIA_IMAGES' "$MANIFEST"; then
    sed -i 's#<application#<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />\n    <uses-permission android:name="android.permission.READ_MEDIA_VIDEO" />\n    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />\n    <application#' "$MANIFEST"
  fi
  grep -q 'android.permission.READ_MEDIA_IMAGES' "$MANIFEST" || fail "Media read permission was not added."

  # Fingerprint unlock (local_auth) needs an AppCompat launch theme and a
  # FragmentActivity (MainActivity.kt overlay extends FlutterFragmentActivity).
  for styles in android/app/src/main/res/values/styles.xml android/app/src/main/res/values-night/styles.xml; do
    if [ -f "$styles" ]; then
      sed -i 's#parent="@android:style/Theme.Light.NoTitleBar"#parent="Theme.AppCompat.Light.NoActionBar"#; s#parent="@android:style/Theme.Black.NoTitleBar"#parent="Theme.AppCompat.NoActionBar"#' "$styles"
    fi
  done
  grep -rq 'Theme.AppCompat' android/app/src/main/res/values/styles.xml || echo "::warning::AppCompat launch theme was not applied; fingerprint unlock may not work (Flutter template changed)."

  # Voice messages: microphone permission (asked at the first recording).
  if ! grep -q 'android.permission.RECORD_AUDIO' "$MANIFEST"; then
    sed -i 's#<application#<uses-permission android:name="android.permission.RECORD_AUDIO" />\n    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />\n    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />\n    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />\n    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n    <uses-permission android:name="android.permission.USE_BIOMETRIC" />\n    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />\n    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />\n    <application#' "$MANIFEST"
  fi
  grep -q 'android.permission.RECORD_AUDIO' "$MANIFEST" || fail "Microphone permission was not added."
  if ! grep -q 'android.permission.CAMERA' "$MANIFEST"; then
    sed -i 's#<application#<uses-permission android:name="android.permission.CAMERA" />\n    <uses-feature android:name="android.hardware.camera" android:required="false" />\n    <application#' "$MANIFEST"
  fi
  grep -q 'android.permission.CAMERA' "$MANIFEST" || fail "Camera permission was not added."

  # Installed application id of this edition (the namespace stays $APP_ID).
  GRADLE_FILE=""
  for candidate in android/app/build.gradle.kts android/app/build.gradle; do
    if [ -f "$candidate" ]; then GRADLE_FILE="$candidate"; break; fi
  done
  [ -n "$GRADLE_FILE" ] || fail "android/app/build.gradle(.kts) not found."
  sed -i "s#\(applicationId[ =]*\)\"$APP_ID\"#\1\"$APPLICATION_ID\"#" "$GRADLE_FILE"
  grep -q "\"$APPLICATION_ID\"" "$GRADLE_FILE" || fail "applicationId $APPLICATION_ID was not applied to $GRADLE_FILE."

  grep -q 'android.permission.INTERNET' "$MANIFEST" || fail "INTERNET permission was not added."
  grep -q 'android:allowBackup="false"' "$MANIFEST" || fail "allowBackup=false was not applied."
  grep -rq "$APP_ID" android/app || fail "Application ID overlay was not applied."

  # Share sheet: accept files sent from other apps (ACTION_SEND[_MULTIPLE]).
  # MainActivity.kt is replaced by our version, which copies shared items into
  # the cache and hands the paths to Dart (lib/features/files/share_intake.dart).
  if ! grep -q 'android.intent.action.SEND' "$MANIFEST"; then
    python3 - "$MANIFEST" <<'PY'
import sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
marker = "</intent-filter>"
idx = text.find(marker)
if idx < 0:
    sys.exit("No <intent-filter> found in the manifest.")
idx += len(marker)
filters = '''
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="*/*" />
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.SEND_MULTIPLE" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="*/*" />
            </intent-filter>'''
open(path, "w", encoding="utf-8").write(text[:idx] + filters + text[idx:])
PY
  fi
  grep -q 'android.intent.action.SEND_MULTIPLE' "$MANIFEST" || fail "Share-sheet intent filters were not added."
  ACTIVITY_DIR="android/app/src/main/kotlin/com/cloudora/app"
  mkdir -p "$ACTIVITY_DIR"
  find android/app/src/main/kotlin -name 'MainActivity.*' -delete
  cp scripts/android/MainActivity.kt "$ACTIVITY_DIR/MainActivity.kt"
  grep -q 'cloudora/share' "$ACTIVITY_DIR/MainActivity.kt" || fail "MainActivity overlay was not applied."
  grep -q 'cloudora/notify' "$ACTIVITY_DIR/MainActivity.kt" || fail "MainActivity notification overlay was not applied."
  grep -q 'cloudora/window' "$ACTIVITY_DIR/MainActivity.kt" || fail "MainActivity screen-protection overlay was not applied."

  # Launcher icon of this edition (original artwork, assets/icon/$EDITION/; see scripts/design/make_icons.py).
  for density in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
    target="android/app/src/main/res/mipmap-$density/ic_launcher.png"
    [ -f "$target" ] || fail "$target was not generated; the template layout changed."
    cp "assets/icon/$EDITION/android_$density.png" "$target"
  done

  # Alternative launcher icons: one mipmap set and one activity-alias each. The default
  # icon is an alias too, so exactly one launcher entry is enabled at a time.
  for variant in aurora midnight sunset mono neon gold plus forest; do
    for density in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
      cp "assets/icon/$EDITION/variants/$variant/android_$density.png" \
        "android/app/src/main/res/mipmap-$density/ic_launcher_$variant.png"
    done
  done
  python3 - "$MANIFEST" <<'PY'
import re, sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
s = re.sub(r'\s*<category android:name="android.intent.category.LAUNCHER"\s*/>', '', s, count=1)
aliases = []
for name, icon, enabled in [("Default", "ic_launcher", "true")] + [
    (v.capitalize(), "ic_launcher_" + v, "false")
    for v in ("aurora", "midnight", "sunset", "mono", "neon", "gold", "plus", "forest")
]:
    aliases.append(
        '    <activity-alias android:name=".Icon%s" android:enabled="%s" android:exported="true" '
        'android:icon="@mipmap/%s" android:targetActivity=".MainActivity">\n'
        '        <intent-filter>\n'
        '            <action android:name="android.intent.action.MAIN" />\n'
        '            <category android:name="android.intent.category.LAUNCHER" />\n'
        '        </intent-filter>\n'
        '    </activity-alias>\n' % (name, enabled, icon))
assert '</application>' in s, 'no </application> in manifest'
open(path, 'w', encoding='utf-8').write(s.replace('</application>', ''.join(aliases) + '    </application>', 1))
PY
  grep -q 'IconDefault' "$MANIFEST" || fail "Launcher icon aliases were not declared."
  if grep -B3 -A3 'android:name=".MainActivity"' "$MANIFEST" | grep -q 'category.LAUNCHER'; then
    fail "MainActivity still has its own launcher entry; the icon aliases would double it."
  fi

  # Native TDLib library (arm64-v8a only in this phase).
  mkdir -p android/app/src/main/jniLibs/arm64-v8a
  cp "$NATIVE_LIB" android/app/src/main/jniLibs/arm64-v8a/libtdjson.so

  # Voice-call engine (only present when the workflow built it, see docs/CALLS.md).
  CALLS_LIB="native/out/calls-android/arm64-v8a/libcloudora_calls.so"
  if [ -f "$CALLS_LIB" ]; then
    cp "$CALLS_LIB" android/app/src/main/jniLibs/arm64-v8a/libcloudora_calls.so
    echo "Call engine included."
  fi

  # Foreground service that keeps an active call alive in the background.
  cp scripts/android/CallService.kt "$ACTIVITY_DIR/CallService.kt"
  if ! grep -q 'CallService' "$MANIFEST"; then
    python3 - "$MANIFEST" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
svc = '    <service android:name=".CallService" android:exported="false" android:foregroundServiceType="microphone" />\n'
assert '</application>' in s, 'no </application> in manifest'
open(p, 'w', encoding="utf-8").write(s.replace('</application>', svc + '    </application>', 1))
PY
  fi
  grep -q 'CallService' "$MANIFEST" || fail "CallService was not declared in the manifest."

  # Foreground service that keeps automatic backup running in the background.
  cp scripts/android/BackupService.kt "$ACTIVITY_DIR/BackupService.kt"
  if ! grep -q 'BackupService' "$MANIFEST"; then
    python3 - "$MANIFEST" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
svc = '    <service android:name=".BackupService" android:exported="false" android:foregroundServiceType="dataSync" />\n'
perm = '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />\n'
assert '</application>' in s, 'no </application> in manifest'
s = s.replace('</application>', svc + '    </application>', 1)
s = s.replace('<application', perm + '    <application', 1)
open(p, 'w', encoding="utf-8").write(s)
PY
  fi
  grep -q 'BackupService' "$MANIFEST" || fail "BackupService was not declared in the manifest."

  # Foreground service that captures the screen for group-call screen sharing.
  cp scripts/android/ScreenShareService.kt "$ACTIVITY_DIR/ScreenShareService.kt"
  if ! grep -q 'ScreenShareService' "$MANIFEST"; then
    python3 - "$MANIFEST" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
svc = '    <service android:name=".ScreenShareService" android:exported="false" android:foregroundServiceType="mediaProjection" />\n'
perm = '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" />\n'
assert '</application>' in s, 'no </application> in manifest'
s = s.replace('</application>', svc + '    </application>', 1)
s = s.replace('<application', perm + '    <application', 1)
open(p, 'w', encoding="utf-8").write(s)
PY
  fi
  grep -q 'ScreenShareService' "$MANIFEST" || fail "ScreenShareService was not declared in the manifest."
fi

# ---- Windows overlay ----------------------------------------------------------------
if [ "$PLATFORM" = "windows" ]; then
  CMAKE_FILE="windows/CMakeLists.txt"
  [ -f "$CMAKE_FILE" ] || fail "$CMAKE_FILE not generated."

  # Window title.
  sed -i "s/L\"cloudora\"/L\"$LABEL\"/" windows/runner/main.cpp
  # The product name decides the per-user data folder (%APPDATA%), so each
  # edition keeps its own sign-in and index.
  sed -i "s/\(\"ProductName\", *\)\"cloudora\"/\1\"$LABEL\"/" windows/runner/Runner.rc
  grep -q "\"ProductName\", *\"$LABEL\"" windows/runner/Runner.rc \
    || echo "::warning::ProductName was not changed in Runner.rc; the data folder keeps its old name."

  # Executable icon.
  [ -f windows/runner/resources/app_icon.ico ] || fail "windows/runner/resources/app_icon.ico was not generated."
  cp "assets/icon/$EDITION/app_icon.ico" windows/runner/resources/app_icon.ico

  # Install TDLib and its dependencies next to the executable so that
  # `flutter build windows` produces a complete, runnable bundle.
  if ! grep -q 'CLOUDORA_NATIVE_DIR' "$CMAKE_FILE"; then
    cat >> "$CMAKE_FILE" <<'CMAKE'

# --- Cloudora: bundle the TDLib runtime (built by scripts/native) -------------
get_filename_component(CLOUDORA_NATIVE_DIR
  "${CMAKE_CURRENT_SOURCE_DIR}/../native/out/windows-x64" ABSOLUTE)
file(GLOB CLOUDORA_NATIVE_DLLS "${CLOUDORA_NATIVE_DIR}/*.dll")
if(NOT CLOUDORA_NATIVE_DLLS)
  message(FATAL_ERROR "No TDLib DLLs found in ${CLOUDORA_NATIVE_DIR}")
endif()
install(FILES ${CLOUDORA_NATIVE_DLLS}
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)

# Optional native call engine (only present when built with `with_calls`).
get_filename_component(CLOUDORA_CALLS_DIR
  "${CMAKE_CURRENT_SOURCE_DIR}/../native/out/calls-windows" ABSOLUTE)
if(EXISTS "${CLOUDORA_CALLS_DIR}/cloudora_calls.dll")
  file(GLOB CLOUDORA_CALLS_DLLS "${CLOUDORA_CALLS_DIR}/*.dll")
  install(FILES ${CLOUDORA_CALLS_DLLS}
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
endif()
CMAKE
  fi
  grep -q 'CLOUDORA_NATIVE_DIR' "$CMAKE_FILE" || fail "Windows CMake overlay was not applied."
fi

echo "Platform '$PLATFORM' generated and overlay applied."
