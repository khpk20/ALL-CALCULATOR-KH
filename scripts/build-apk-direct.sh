#!/usr/bin/env bash
set -euo pipefail

# Builds a signed, installable, offline Android APK directly with Android SDK
# build-tools (aapt2 + javac + d8 + zipalign + apksigner) — no Gradle required!

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
JDK_DIR="${JDK_DIR:-$HOME/jdk21}"
SDK_DIR="${ANDROID_HOME:-$HOME/android-sdk}"
API_LEVEL="${API_LEVEL:-35}"
BUILD_TOOLS="${BUILD_TOOLS:-35.0.0}"

ANDROID_JAR="$SDK_DIR/platforms/android-$API_LEVEL/android.jar"
BT="$SDK_DIR/build-tools/$BUILD_TOOLS"
JAVAC="$JDK_DIR/bin/javac"
KEYTOOL="$JDK_DIR/bin/keytool"

if [ ! -f "$ANDROID_JAR" ] || [ ! -x "$BT/aapt2" ] || [ ! -x "$JAVAC" ]; then
  echo "Android SDK or JDK 21 missing. Run: bash scripts/setup-android-sdk.sh"
  exit 1
fi

WORK="/tmp/scicalc-direct-apk"
rm -rf "$WORK"
mkdir -p "$WORK/src/com/scicalc/offline" \
         "$WORK/res/mipmap-xxxhdpi" \
         "$WORK/res/values" \
         "$WORK/assets" \
         "$WORK/obj" \
         "$WORK/dex"

# Copy offline single-file HTML calculator & launcher icon
if [ -f "$ROOT_DIR/dist/index.html" ]; then
  cp "$ROOT_DIR/dist/index.html" "$WORK/assets/index.html"
else
  cp "$ROOT_DIR/index.html" "$WORK/assets/index.html"
fi
cp "$ROOT_DIR/public/pwa-192x192.png" "$WORK/res/mipmap-xxxhdpi/ic_launcher.png"

cat > "$WORK/res/values/strings.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="app_name">SciCal-KH</string>
</resources>
EOF

cat > "$WORK/AndroidManifest.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.scicalc.offline"
    android:versionCode="19"
    android:versionName="1.5.12">

    <uses-sdk android:minSdkVersion="24" android:targetSdkVersion="35" />
    <uses-permission android:name="android.permission.INTERNET" />

    <application
        android:label="@string/app_name"
        android:icon="@mipmap/ic_launcher"
        android:theme="@android:style/Theme.DeviceDefault.NoActionBar"
        android:allowBackup="true"
        android:hardwareAccelerated="true">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:configChanges="orientation|screenSize|keyboardHidden">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

cat > "$WORK/src/com/scicalc/offline/MainActivity.java" <<'EOF'
package com.scicalc.offline;

import android.app.Activity;
import android.os.Bundle;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

public class MainActivity extends Activity {
    private WebView webView;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        webView = new WebView(this);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setBuiltInZoomControls(false);
        settings.setDisplayZoomControls(false);
        settings.setLoadWithOverviewMode(true);
        settings.setUseWideViewPort(true);
        webView.setWebChromeClient(new WebChromeClient());
        webView.setWebViewClient(new WebViewClient());
        webView.loadUrl("file:///android_asset/index.html");
        setContentView(webView);
    }

    @Override
    public void onBackPressed() {
        if (webView == null) {
            super.onBackPressed();
            return;
        }
        webView.evaluateJavascript(
            "(function(){return window.__scicalcHandleBack ? !!window.__scicalcHandleBack() : false;})()",
            new ValueCallback<String>() {
                @Override
                public void onReceiveValue(String value) {
                    if (!"true".equals(value)) {
                        if (webView.canGoBack()) {
                            webView.goBack();
                        } else {
                            MainActivity.super.onBackPressed();
                        }
                    }
                }
            }
        );
    }
}
EOF

echo "==> 1/5 Compiling resources with aapt2"
"$BT/aapt2" compile --dir "$WORK/res" -o "$WORK/res.zip"
"$BT/aapt2" link -I "$ANDROID_JAR" \
  --manifest "$WORK/AndroidManifest.xml" \
  -o "$WORK/unsigned.apk" \
  "$WORK/res.zip" \
  --java "$WORK/src" \
  -A "$WORK/assets" \
  --auto-add-overlay

echo "==> 2/5 Compiling Java sources with javac"
"$JAVAC" --release 11 -cp "$ANDROID_JAR" -d "$WORK/obj" \
  "$WORK/src/com/scicalc/offline/MainActivity.java" \
  "$WORK/src/com/scicalc/offline/R.java"

echo "==> 3/5 Converting bytecode to classes.dex with d8"
JAVA_HOME="$JDK_DIR" PATH="$JDK_DIR/bin:$PATH" "$BT/d8" \
  --lib "$ANDROID_JAR" \
  --min-api 24 \
  --output "$WORK/dex" \
  "$WORK/obj/com/scicalc/offline/"*.class

python3 -c "import zipfile; z = zipfile.ZipFile('$WORK/unsigned.apk', 'a', zipfile.ZIP_DEFLATED); z.write('$WORK/dex/classes.dex', 'classes.dex'); z.close()"

echo "==> 4/5 Aligning APK with zipalign"
"$BT/zipalign" -f -p 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"

echo "==> 5/5 Signing APK with apksigner"
KEYSTORE="$HOME/.android/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
  mkdir -p "$HOME/.android"
  "$KEYTOOL" -genkeypair -v -keystore "$KEYSTORE" -storepass android \
    -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 \
    -validity 10000 -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
fi

OUT_APK="$ROOT_DIR/public/SciCal-KH.apk"
mkdir -p "$ROOT_DIR/public"
JAVA_HOME="$JDK_DIR" PATH="$JDK_DIR/bin:$PATH" "$BT/apksigner" sign \
  --ks "$KEYSTORE" --ks-pass pass:android --key-pass pass:android \
  --out "$OUT_APK" "$WORK/aligned.apk"
rm -f "$OUT_APK.idsig"

echo "==> Verifying signature and metadata"
JAVA_HOME="$JDK_DIR" PATH="$JDK_DIR/bin:$PATH" "$BT/apksigner" verify "$OUT_APK"
"$BT/aapt2" dump badging "$OUT_APK" | head -n 5
ls -lh "$OUT_APK"
