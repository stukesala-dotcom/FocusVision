#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
sdk="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
api="$(ls -1 "$sdk/platforms" | sed -n 's/^android-\([0-9]*\)$/\1/p' | sort -n | tail -1)"
test "$api" -ge 34
android="$sdk/platforms/android-$api/android.jar"
export PATH="$sdk/build-tools/34.0.0:$PATH"
mkdir -p obj
tmp=$(mktemp -d "$PWD/obj/build.XXXXXX")
mkdir -p "$tmp/classes" "$tmp/package"
export TMPDIR="$tmp"
export JAVA_TOOL_OPTIONS="-Djava.io.tmpdir=$tmp -XX:-UsePerfData"
aapt package -f -M AndroidManifest.xml -S res -I "$android" -F "$tmp/package/raw.apk"
javac --release 8 -encoding UTF-8 -classpath "$android" -d "$tmp/classes" src/*.java
d8 --lib "$android" --min-api 34 --output "$tmp/package" "$tmp"/classes/app/focusvision/mobile/*.class
(cd "$tmp/package" && aapt add raw.apk classes*.dex >/dev/null)
zipalign -f 4 "$tmp/package/raw.apk" "$tmp/unsigned.apk"
signing="${SIGNING_DIR:-$PWD/signing}"
mkdir -p "$signing"
if [[ ! -e "$signing/vision.jks" && ! -e "$signing/pass" ]]; then
    openssl rand -hex 32 > "$signing/pass"
    keytool -genkeypair -keystore "$signing/vision.jks" -storepass:file "$signing/pass" -keypass:file "$signing/pass" -alias focus -dname "CN=Focus Vision Local Build" -keyalg RSA -keysize 3072 -validity 10000
fi
test -s "$signing/vision.jks" && test -s "$signing/pass"
apksigner sign --ks "$signing/vision.jks" --ks-pass "file:$signing/pass" --v4-signing-enabled false --out "$tmp/vision.apk" "$tmp/unsigned.apk"
apksigner verify --verbose "$tmp/vision.apk"
aapt dump badging "$tmp/vision.apk" | grep -E '^(package|sdkVersion|targetSdkVersion|launchable-activity|native-code|uses-permission)'
apksigner verify --print-certs "$tmp/vision.apk" | grep 'certificate SHA-256 digest' > "$tmp/v2-cert-hash"
mv "$tmp/vision.apk" vision.apk
shasum -a 256 vision.apk
