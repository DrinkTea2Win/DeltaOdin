#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/android"
STAGE_DIR="$BUILD_DIR/stage"
SDK_ROOT="${ANDROID_SDK_ROOT:-/home/ubuntu/Android/Sdk}"
BUILD_TOOLS="${BUILD_TOOLS:-35.0.0}"
PLATFORM="${PLATFORM:-android-35}"
PACKAGE_NAME="dev.odineyes.client"
NDK_ROOT="${ANDROID_NDK_ROOT:-}"

fail() {
    echo "error: $*" >&2
    exit 1
}

need_file() {
    [[ -f "$1" ]] || fail "required file not found: $1"
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || fail "required command not found: $1"
}

need_cmd zip
need_cmd keytool

[[ -d "$SDK_ROOT" ]] || fail "Android SDK not found at $SDK_ROOT (set ANDROID_SDK_ROOT)"
AAPT2="$SDK_ROOT/build-tools/$BUILD_TOOLS/aapt2"
ZIPALIGN="$SDK_ROOT/build-tools/$BUILD_TOOLS/zipalign"
APKSIGNER="$SDK_ROOT/build-tools/$BUILD_TOOLS/apksigner"
ANDROID_JAR="$SDK_ROOT/platforms/$PLATFORM/android.jar"
need_file "$AAPT2"
need_file "$ZIPALIGN"
need_file "$APKSIGNER"
need_file "$ANDROID_JAR"

if [[ -z "$NDK_ROOT" ]]; then
    NDK_ROOT="$(find "$SDK_ROOT/ndk" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1)"
fi
[[ -n "$NDK_ROOT" && -d "$NDK_ROOT" ]] || fail "Android NDK not found under $SDK_ROOT/ndk (or set ANDROID_NDK_ROOT)"

TOOLCHAIN="$NDK_ROOT/toolchains/llvm/prebuilt"
HOST_TAG=""
for candidate in linux-x86_64 linux-aarch64 darwin-x86_64 darwin-arm64; do
    if [[ -d "$TOOLCHAIN/$candidate/bin" ]]; then HOST_TAG="$candidate"; break; fi
done
[[ -n "$HOST_TAG" ]] || fail "could not find an NDK host toolchain under $TOOLCHAIN"
TOOL_BIN="$TOOLCHAIN/$HOST_TAG/bin"
CLANG="$TOOL_BIN/aarch64-linux-android28-clang"
need_file "$CLANG"
GLUE_DIR="$NDK_ROOT/sources/android/native_app_glue"
need_file "$GLUE_DIR/android_native_app_glue.c"

mkdir -p "$BUILD_DIR" "$STAGE_DIR/lib/arm64-v8a"
rm -f "$STAGE_DIR/lib/arm64-v8a/"*.so
ODIN_CORE_SO="$BUILD_DIR/libodineyes_core.so"
HAVE_ODIN_CORE=0

echo "==> Trying Odin Android ARM64 shared library"
if command -v odin >/dev/null 2>&1 && odin build "$ROOT_DIR/src/platform" -build-mode:shared -target:android_arm64 -out:"$ODIN_CORE_SO"; then
    if [[ -f "$ODIN_CORE_SO" ]]; then
        HAVE_ODIN_CORE=1
        echo "==> Odin bridge built: $ODIN_CORE_SO"
    else
        echo "warning: Odin reported success but did not produce $ODIN_CORE_SO; using C-only viewer" >&2
    fi
else
    echo "warning: this Odin toolchain could not produce an Android ARM64 shared library with the default runtime/linker settings." >&2
    echo "warning: packaging the standalone C NativeActivity; the optional Odin face-count bridge is disabled." >&2
fi

C_FLAGS=(-std=c11 -O2 -fPIC -shared -Wno-unused-parameter)
ODIN_LINK_FLAGS=()
if [[ "$HAVE_ODIN_CORE" -eq 1 ]]; then
    C_FLAGS+=(-DHAVE_ODIN_CORE)
    ODIN_LINK_FLAGS+=(-L"$BUILD_DIR" -lodineyes_core)
fi

echo "==> Building NativeActivity / EGL / GLES 3.0 library"
"$CLANG" "${C_FLAGS[@]}" \
    -I"$GLUE_DIR" \
    "$ROOT_DIR/packaging/android/native_main.c" \
    "$GLUE_DIR/android_native_app_glue.c" \
    "${ODIN_LINK_FLAGS[@]}" \
    -Wl,-soname,libodineyes.so \
    -landroid -llog -lEGL -lGLESv3 -ldl -lm \
    -o "$STAGE_DIR/lib/arm64-v8a/libodineyes.so"

if [[ "$HAVE_ODIN_CORE" -eq 1 ]]; then
    cp "$ODIN_CORE_SO" "$STAGE_DIR/lib/arm64-v8a/libodineyes_core.so"
fi

MANIFEST="$ROOT_DIR/packaging/android/AndroidManifest.xml"
need_file "$MANIFEST"
UNSIGNED="$BUILD_DIR/OdinEyes-unsigned.apk"
ALIGNED="$BUILD_DIR/OdinEyes-aligned.apk"
FINAL_APK="$ROOT_DIR/build/OdinEyes-debug.apk"
KEYSTORE="$BUILD_DIR/odineyes-debug.keystore"

echo "==> Linking APK manifest"
"$AAPT2" link \
    -o "$UNSIGNED" \
    --manifest "$MANIFEST" \
    -I "$ANDROID_JAR" \
    --min-sdk-version 28 \
    --target-sdk-version 35 \
    --version-code 1 \
    --version-name 0.1.0

echo "==> Adding arm64-v8a native libraries"
(
    cd "$STAGE_DIR"
    zip -q -r "$UNSIGNED" lib
)

echo "==> Aligning APK"
"$ZIPALIGN" -f -p 4 "$UNSIGNED" "$ALIGNED"

if [[ ! -f "$KEYSTORE" ]]; then
    echo "==> Creating local debug signing key"
    keytool -genkeypair -noprompt -v \
        -keystore "$KEYSTORE" \
        -storepass android \
        -alias androiddebugkey \
        -keypass android \
        -dname "CN=Android Debug,O=Android,C=US" \
        -keyalg RSA -keysize 2048 -validity 10000
fi

echo "==> Signing APK"
"$APKSIGNER" sign \
    --ks "$KEYSTORE" \
    --ks-key-alias androiddebugkey \
    --ks-pass pass:android \
    --key-pass pass:android \
    --out "$FINAL_APK" \
    "$ALIGNED"
"$APKSIGNER" verify --verbose "$FINAL_APK"

echo "==> APK ready: $FINAL_APK"
if [[ "$HAVE_ODIN_CORE" -eq 0 ]]; then
    echo "WARNING: Odin core was not linked; this APK contains the standalone C GLES3 viewer only." >&2
fi
