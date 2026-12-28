# Apache Cordova Automated APK Build

Package the offline single-file HTML Scientific Calculator into a signed Android APK with a single command—no manual Android Studio or SDK setup required.

## Quick Start

**Debug APK** (automatically installs JDK 21, Android SDK API 35/36, accepts licenses, writes `config.xml` + `build.json`, signs, and verifies):
```bash
bash scripts/build-cordova-apk.sh --debug
```

**Release APK** (generates or reuses a release keystore automatically):
```bash
bash scripts/build-cordova-apk.sh --release
```

**Release APK with your own keystore:**
```bash
bash scripts/build-cordova-apk.sh --release \
  --keystore /path/to/my-release.keystore \
  --storepass "YOUR_STORE_PASS" \
  --alias "my-key-alias" \
  --keypass "YOUR_KEY_PASS" \
  --app-id "com.yourname.scicalc" \
  --version "1.0.0"
```

## Validate Without Waiting for Gradle
```bash
bash scripts/build-cordova-apk.sh --dry-run
```

## Fast No-Gradle Alternative (Sandboxed / Low-RAM Machines)
If Gradle is slow or times out in a restricted container, build the exact same offline calculator directly with official Android SDK tools (`aapt2` + `javac` + `d8` + `zipalign` + `apksigner`) in under 10 seconds:
```bash
bash scripts/build-apk-direct.sh
```
Output: `public/scientific-calculator.apk`
