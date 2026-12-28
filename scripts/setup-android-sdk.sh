#!/usr/bin/env bash
set -euo pipefail

# Reusable Android SDK + JDK 21 setup script (Linux x86_64)
# Installs into $HOME/jdk21 and $HOME/android-sdk without requiring sudo.

JDK_DIR="${JDK_DIR:-$HOME/jdk21}"
SDK_DIR="${ANDROID_HOME:-$HOME/android-sdk}"
CMDLINE_URL="https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip"
JDK_URL="https://api.adoptium.net/v3/binary/latest/21/ga/linux/x64/jdk/hotspot/normal/eclipse"

echo "==> Checking JDK 21 in $JDK_DIR"
if [ ! -x "$JDK_DIR/bin/javac" ]; then
  mkdir -p "$JDK_DIR"
  curl -fSL "$JDK_URL" -o /tmp/jdk21.tar.gz
  tar -xzf /tmp/jdk21.tar.gz -C "$JDK_DIR" --strip-components=1
  rm -f /tmp/jdk21.tar.gz
fi
"$JDK_DIR/bin/java" -version

echo "==> Checking Android command-line tools in $SDK_DIR"
if [ ! -x "$SDK_DIR/cmdline-tools/latest/bin/sdkmanager" ]; then
  mkdir -p "$SDK_DIR/cmdline-tools"
  curl -fSL "$CMDLINE_URL" -o /tmp/cmdline-tools.zip
  rm -rf /tmp/cmdline-unpack
  unzip -q -o /tmp/cmdline-tools.zip -d /tmp/cmdline-unpack
  rm -rf "$SDK_DIR/cmdline-tools/latest"
  mv /tmp/cmdline-unpack/cmdline-tools "$SDK_DIR/cmdline-tools/latest"
  rm -rf /tmp/cmdline-tools.zip /tmp/cmdline-unpack
fi

export JAVA_HOME="$JDK_DIR"
export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"

echo "==> Accepting Android SDK licenses"
yes | sdkmanager --sdk_root="$ANDROID_HOME" --licenses >/dev/null 2>&1 || true

echo "==> Installing platform-tools, API 35/36 platforms, and build-tools"
sdkmanager --sdk_root="$ANDROID_HOME" \
  "platform-tools" \
  "platforms;android-35" \
  "build-tools;35.0.0" \
  "platforms;android-36" \
  "build-tools;36.0.0" >/dev/null

# Persist environment variables for future shells
PROFILE_FILE="$HOME/.bashrc"
if [ -f "$PROFILE_FILE" ] && ! grep -q "ANDROID_SDK_ROOT" "$PROFILE_FILE"; then
  {
    echo ""
    echo "export JAVA_HOME=\"$JDK_DIR\""
    echo "export ANDROID_HOME=\"$SDK_DIR\""
    echo "export ANDROID_SDK_ROOT=\"$SDK_DIR\""
    echo "export PATH=\"\$JAVA_HOME/bin:\$ANDROID_HOME/cmdline-tools/latest/bin:\$ANDROID_HOME/platform-tools:\$PATH\""
  } >> "$PROFILE_FILE"
fi

# Configure android/local.properties if an Android project directory exists
if [ -d "android" ]; then
  printf "sdk.dir=%s\n" "$ANDROID_HOME" > android/local.properties
fi

echo "==> Android SDK setup complete!"
echo "    JAVA_HOME=$JAVA_HOME"
echo "    ANDROID_HOME=$ANDROID_HOME"
ls "$ANDROID_HOME/platforms" "$ANDROID_HOME/build-tools"
