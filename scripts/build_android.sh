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
for candidate in linux-x86_64 linux-aarch64 linux-arm64 darwin-x86_64 darwin-arm64; do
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
ODIN_CORE_OBJ="$BUILD_DIR/odin_core.o"
ODIN_LOG="$BUILD_DIR/odin_core_build.log"
HAVE_ODIN_CORE=0

if command -v odin >/dev/null 2>&1; then
    echo "==> Building Odin core object (freestanding ARM64)"
    rm -f "$ODIN_CORE_OBJ"
    if odin build "$ROOT_DIR/src/platform" -target:freestanding_arm64 -build-mode:obj -no-crt -out:"$ODIN_CORE_OBJ" >"$ODIN_LOG" 2>&1 && [[ -f "$ODIN_CORE_OBJ" ]]; then
        HAVE_ODIN_CORE=1
        echo "==> Odin freestanding object built: $ODIN_CORE_OBJ"
    else
        echo "warning: freestanding_arm64 object build failed; trying linux_arm64 PIC." >&2
        sed 's/^/odin: /' "$ODIN_LOG" >&2
        rm -f "$ODIN_CORE_OBJ"
        if odin build "$ROOT_DIR/src/platform" -target:linux_arm64 -build-mode:obj -reloc-mode:pic -out:"$ODIN_CORE_OBJ" >"$ODIN_LOG" 2>&1 && [[ -f "$ODIN_CORE_OBJ" ]]; then
            HAVE_ODIN_CORE=1
            echo "==> Odin linux_arm64 PIC object built: $ODIN_CORE_OBJ"
        else
            echo "error: linux_arm64 PIC object build also failed; continuing with C-only viewer." >&2
            sed 's/^/odin: /' "$ODIN_LOG" >&2
            rm -f "$ODIN_CORE_OBJ"
        fi
    fi
else
    echo "warning: Odin compiler not found; continuing with C-only viewer." >&2
fi

build_native() {
    local include_odin="$1"
    local -a odin_flags=()
    if [[ "$include_odin" -eq 1 ]]; then
        odin_flags+=(-DHAVE_ODIN_CORE "$ODIN_CORE_OBJ")
    fi
    "$CLANG" -std=c11 -O2 -fPIC -shared -Wno-unused-parameter \
        "${odin_flags[@]}" \
        -I"$GLUE_DIR" \
        "$ROOT_DIR/packaging/android/native_main.c" \
        "$GLUE_DIR/android_native_app_glue.c" \
        -Wl,-soname,libodineyes.so \
        -landroid -llog -lEGL -lGLESv3 -ldl -lm \
        -o "$STAGE_DIR/lib/arm64-v8a/libodineyes.so"
}

echo "==> Building NativeActivity / EGL / GLES 3.0 library"
if [[ "$HAVE_ODIN_CORE" -eq 1 ]]; then
    if build_native 1; then
        echo "==> Odin core object linked into libodineyes.so"
    else
        echo "error: Android linker rejected odin_core.o; retrying standalone C viewer." >&2
        HAVE_ODIN_CORE=0
        rm -f "$STAGE_DIR/lib/arm64-v8a/libodineyes.so"
        build_native 0
    fi
else
    build_native 0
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

echo "==> Adding arm64-v8a native library"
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
