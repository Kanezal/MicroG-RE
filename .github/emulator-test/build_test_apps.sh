#!/usr/bin/env bash
# Builds the test apps with the tools of the Android SDK alone, apart from the project.
set -euo pipefail

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?no Android SDK}}"
BUILD_TOOLS="$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)"
ANDROID_JAR="$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar"
SRC=".github/emulator-test/app"
OUT="build/emulator-test"

rm -rf "$OUT"
mkdir -p "$OUT/classes" "$OUT/dex"

javac -source 8 -target 8 -bootclasspath "$ANDROID_JAR" -d "$OUT/classes" \
    "$SRC/java/com/example/spooftest/MainActivity.java"
"$BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --min-api 26 --output "$OUT/dex" $(find "$OUT/classes" -name '*.class')

for key in key1 key2; do
    keytool -genkeypair -keystore "$OUT/$key.jks" -storepass android -keypass android -alias test \
        -keyalg RSA -keysize 2048 -validity 1000 -dname "CN=Spoof Test $key" >/dev/null 2>&1
done

# build_apk <name> <manifest> <package name> <key>
build_apk() {
    "$BUILD_TOOLS/aapt2" link -o "$OUT/$1-unsigned.apk" --manifest "$SRC/$2" -I "$ANDROID_JAR" \
        --min-sdk-version 26 --target-sdk-version 34 --rename-manifest-package "$3"
    (cd "$OUT/dex" && zip -q "../$1-unsigned.apk" classes.dex)
    "$BUILD_TOOLS/zipalign" -f 4 "$OUT/$1-unsigned.apk" "$OUT/$1-aligned.apk"
    "$BUILD_TOOLS/apksigner" sign --ks "$OUT/$4.jks" --ks-pass pass:android --key-pass pass:android \
        --out "$OUT/$1.apk" "$OUT/$1-aligned.apk"
    echo "built $OUT/$1.apk"
}

build_apk claim-key1 AndroidManifest-claim.xml com.example.spooftest key1
build_apk claim-key2 AndroidManifest-claim.xml com.example.spooftest key2
build_apk name-only AndroidManifest-plain.xml com.example.spooftest.youtube key1
build_apk claim-second AndroidManifest-claim.xml com.example.spooftest.second key1
