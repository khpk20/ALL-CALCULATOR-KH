#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Automated Apache Cordova Android APK Build Wrapper
# Packages the offline single-file HTML Scientific Calculator into a signed APK
# with automatic OpenJDK 21 + Android SDK + Keystore + build.json setup.
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${CORDOVA_WORK_DIR:-/tmp/scicalc-cordova}"
BUILD_MODE="debug"
SKIP_SDK="false"
APP_ID="com.scicalc.offline"
APP_VERSION="1.0.0"
KEYSTORE=""
STOREPASS=""
KEY_ALIAS=""
KEYPASS=""
OUT_APK="$ROOT_DIR/public/scientific-calculator-cordova.apk"

usage() {
  cat <<'EOF'
Usage: bash scripts/build-cordova-apk.sh [options]

Options:
  --debug              Build a debug-signed APK (default)
  --release            Build a release-signed APK (generates keystore if omitted)
  --keystore <path>    Path to JKS/PKCS12 keystore for signing
  --storepass <pass>   Keystore password
  --alias <name>       Key alias inside the keystore
  --keypass <pass>     Key password (defaults to --storepass)
  --app-id <id>        Override Android package ID (default: com.scicalc.offline)
  --version <ver>      Override app version (default: 1.0.0)
  --out <path>         Output APK path (default: public/scientific-calculator-cordova.apk)
  --skip-sdk           Skip automatic JDK/Android SDK installation check
  --dry-run            Validate config, stage Cordova project, and skip Gradle compile
  -h, --help           Show this help message
EOF
}

DRY_RUN="false"
while [ $# -gt 0 ]; do
  case "$1" in
    --debug) BUILD_MODE="debug"; shift ;;
    --release) BUILD_MODE="release"; shift ;;
    --keystore) KEYSTORE="$2"; shift 2 ;;
    --storepass) STOREPASS="$2"; shift 2 ;;
    --alias) KEY_ALIAS="$2"; shift 2 ;;
    --keypass) KEYPASS="$2"; shift 2 ;;
    --app-id) APP_ID="$2"; shift 2 ;;
    --version) APP_VERSION="$2"; shift 2 ;;
    --out) OUT_APK="$2"; shift 2 ;;
    --skip-sdk) SKIP_SDK="true"; shift ;;
    --dry-run) DRY_RUN="true"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1"; usage; exit 1 ;;
  esac
done

echo "==> [1/6] Checking Java 21 & Android SDK"
JDK_DIR="${JAVA_HOME:-$HOME/jdk21}"
SDK_DIR="${ANDROID_HOME:-$HOME/android-sdk}"

if [ "$SKIP_SDK" = "false" ]; then
  if [ ! -x "$JDK_DIR/bin/javac" ] || [ ! -f "$SDK_DIR/platforms/android-35/android.jar" ]; then
    echo "    Missing JDK 21 or Android SDK API 35 — running scripts/setup-android-sdk.sh"
    bash "$ROOT_DIR/scripts/setup-android-sdk.sh"
  fi
fi

export JAVA_HOME="$JDK_DIR"
export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$HOME/.local/bin:$PATH"

if ! command -v javac >/dev/null 2>&1 || [ ! -f "$ANDROID_HOME/platforms/android-35/android.jar" ]; then
  echo "ERROR: JDK 21 or Android SDK API 35 not available at $ANDROID_HOME."
  echo "Run: bash scripts/setup-android-sdk.sh"
  exit 1
fi

echo "==> [2/6] Staging offline web bundle & Cordova config.xml"
HTML_SRC="$ROOT_DIR/dist/index.html"
if [ ! -f "$HTML_SRC" ]; then
  echo "    dist/index.html not found; building web app with npm run build..."
  npm --prefix "$ROOT_DIR" run build
fi
[ -f "$HTML_SRC" ] || HTML_SRC="$ROOT_DIR/index.html"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/www" "$WORK_DIR/res/icon/android"
cp "$HTML_SRC" "$WORK_DIR/www/index.html"

# Copy local PWA assets if present (keep bundle 100% offline)
for f in icon.svg manifest.webmanifest pwa-192x192.png pwa-512x512.png pwa-maskable-512x512.png apple-touch-icon.png; do
  if [ -f "$ROOT_DIR/public/$f" ]; then
    cp "$ROOT_DIR/public/$f" "$WORK_DIR/www/$f"
  fi
done

if [ -f "$ROOT_DIR/public/pwa-512x512.png" ]; then
  cp "$ROOT_DIR/public/pwa-512x512.png" "$WORK_DIR/res/icon/android/icon.png"
elif [ -f "$ROOT_DIR/public/pwa-192x192.png" ]; then
  cp "$ROOT_DIR/public/pwa-192x192.png" "$WORK_DIR/res/icon/android/icon.png"
fi

# Generate config.xml safely with requested appId & version
python3 - "$ROOT_DIR/cordova-config.xml" "$WORK_DIR/config.xml" "$APP_ID" "$APP_VERSION" <<'PY'
import sys, xml.etree.ElementTree as ET
src, dst, app_id, app_ver = sys.argv[1:5]
ET.register_namespace("", "http://www.w3.org/ns/widgets")
ET.register_namespace("cdv", "http://cordova.apache.org/ns/1.0")
tree = ET.parse(src)
root = tree.getroot()
root.attrib["id"] = app_id
root.attrib["version"] = app_ver
tree.write(dst, encoding="utf-8", xml_declaration=True)
PY

echo "==> [3/6] Preparing signing keystore ($BUILD_MODE mode)"
if [ "$BUILD_MODE" = "release" ]; then
  if [ -z "$KEYSTORE" ]; then
    KEYSTORE="$HOME/.android/scicalc-release.keystore"
    KEY_ALIAS="${KEY_ALIAS:-scicalc}"
    STOREPASS="${STOREPASS:-scicalc-release-pass}"
    KEYPASS="${KEYPASS:-$STOREPASS}"
    if [ ! -f "$KEYSTORE" ]; then
      mkdir -p "$HOME/.android"
      echo "    Generating new release keystore at $KEYSTORE"
      keytool -genkeypair -v -keystore "$KEYSTORE" -storepass "$STOREPASS" \
        -alias "$KEY_ALIAS" -keypass "$KEYPASS" -keyalg RSA -keysize 2048 \
        -validity 10000 -dname "CN=Scientific Calculator,O=SciCalc,C=US" >/dev/null 2>&1
    fi
  else
    KEY_ALIAS="${KEY_ALIAS:-scicalc}"
    KEYPASS="${KEYPASS:-$STOREPASS}"
    if [ -z "$STOREPASS" ]; then
      echo "ERROR: --storepass is required when specifying a custom --keystore."
      exit 1
    fi
  fi
else
  KEYSTORE="${KEYSTORE:-$HOME/.android/debug.keystore}"
  STOREPASS="${STOREPASS:-android}"
  KEY_ALIAS="${KEY_ALIAS:-androiddebugkey}"
  KEYPASS="${KEYPASS:-android}"
  if [ ! -f "$KEYSTORE" ]; then
    mkdir -p "$HOME/.android"
    keytool -genkeypair -v -keystore "$KEYSTORE" -storepass "$STOREPASS" \
      -alias "$KEY_ALIAS" -keypass "$KEYPASS" -keyalg RSA -keysize 2048 \
      -validity 10000 -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
  fi
fi

python3 - "$WORK_DIR/build.json" "$BUILD_MODE" "$KEYSTORE" "$STOREPASS" "$KEY_ALIAS" "$KEYPASS" <<'PY'
import json, sys
out, mode, ks, sp, alias, kp = sys.argv[1:7]
cfg = {
    "android": {
        mode: {
            "keystore": ks,
            "storePassword": sp,
            "alias": alias,
            "password": kp,
            "keystoreType": "jks",
            "packageType": "apk",
        }
    }
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2)
PY

printf '{"name":"scicalc-cordova","version":"%s","private":true}\n' "$APP_VERSION" > "$WORK_DIR/package.json"

if [ "$DRY_RUN" = "true" ]; then
  echo "==> Dry-run complete! Staged Cordova workspace verified at: $WORK_DIR"
  ls -la "$WORK_DIR" "$WORK_DIR/www"
  exit 0
fi

echo "==> [4/6] Installing Apache Cordova & cordova-android in isolated workspace"
npm --prefix "$WORK_DIR" install --no-audit --no-fund cordova cordova-android

CORDOVA_BIN="$WORK_DIR/node_modules/.bin/cordova"
echo "==> [5/6] Adding Android platform & building signed $BUILD_MODE APK"
env -C "$WORK_DIR" "$CORDOVA_BIN" platform add android --no-telemetry
printf "sdk.dir=%s\n" "$ANDROID_HOME" > "$WORK_DIR/platforms/android/local.properties"

env -C "$WORK_DIR" "$CORDOVA_BIN" build android "--$BUILD_MODE" \
  --buildConfig="$WORK_DIR/build.json" \
  --no-telemetry -- --gradleArg=--no-daemon

BUILT_APK="$(find "$WORK_DIR/platforms/android/app/build/outputs/apk/$BUILD_MODE" -name '*.apk' | head -n 1 || true)"
if [ -z "$BUILT_APK" ] || [ ! -f "$BUILT_APK" ]; then
  echo "ERROR: Cordova build finished but no APK was found."
  echo "Tip: In constrained containers where Gradle times out, use: bash scripts/build-apk-direct.sh"
  exit 1
fi

echo "==> [6/6] Copying & verifying signed APK"
mkdir -p "$(dirname "$OUT_APK")"
cp "$BUILT_APK" "$OUT_APK"

if command -v apksigner >/dev/null 2>&1; then
  apksigner verify --verbose "$OUT_APK" | head -n 8
fi

echo "SUCCESS: Signed Cordova APK ready at $OUT_APK"
ls -lh "$OUT_APK"
