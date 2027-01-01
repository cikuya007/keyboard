#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="${REPO_DIR}/app"
BUILD_DIR="${REPO_DIR}/build"
DIST_DIR="${REPO_DIR}/dist"
OUT_APK="${OUT_APK:-${DIST_DIR}/keyboard.apk}"

# Load optional keystore.properties (gitignored)
PROPS_FILE="${REPO_DIR}/keystore.properties"
if [ -f "${PROPS_FILE}" ]; then
    while IFS='=' read -r key value || [ -n "${key}" ]; do
        key="${key#"${key%%[![:space:]]*}"}"
        key="${key%"${key##*[![:space:]]}"}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        value="${value%$'\r'}"
        [[ -z "${key}" || "${key}" == \#* ]] && continue
        case "${key}" in
            storeFile)     KEYSTORE_PATH="${KEYSTORE_PATH:-${value}}" ;;
            keyAlias)      KEY_ALIAS="${KEY_ALIAS:-${value}}" ;;
            storePassword) KEYSTORE_PASS="${KEYSTORE_PASS:-${value}}" ;;
            keyPassword)   KEY_PASS="${KEY_PASS:-${value}}" ;;
        esac
    done < "${PROPS_FILE}"
fi

# Resolve relative storeFile against repo directory
if [ -n "${KEYSTORE_PATH:-}" ] && [[ "${KEYSTORE_PATH}" != /* ]]; then
    KEYSTORE_PATH="${REPO_DIR}/${KEYSTORE_PATH}"
fi

# Locate Android SDK
SDK_ROOT="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "${SDK_ROOT}" ]; then
    for candidate in \
        "/opt/homebrew/share/android-commandlinetools" \
        "${HOME}/Library/Android/sdk" \
        "${HOME}/Android/Sdk"; do
        if [ -d "${candidate}" ]; then
            SDK_ROOT="${candidate}"
            break
        fi
    done
fi

if [ -z "${SDK_ROOT}" ] || [ ! -d "${SDK_ROOT}" ]; then
    echo "Error: Android SDK not found. Set ANDROID_HOME or ANDROID_SDK_ROOT." >&2
    exit 1
fi

# Pick build-tools version
if [ -n "${BUILD_TOOLS_VERSION:-}" ]; then
    BUILD_TOOLS="${SDK_ROOT}/build-tools/${BUILD_TOOLS_VERSION}"
else
    LATEST_BT="$(ls -1 "${SDK_ROOT}/build-tools" 2>/dev/null | sort -V | tail -n 1 || true)"
    BUILD_TOOLS="${SDK_ROOT}/build-tools/${LATEST_BT}"
fi

# Pick compile SDK platform
if [ -n "${COMPILE_SDK:-}" ]; then
    PLATFORM_JAR="${SDK_ROOT}/platforms/android-${COMPILE_SDK}/android.jar"
else
    LATEST_PLATFORM="$(ls -1 "${SDK_ROOT}/platforms" 2>/dev/null | grep '^android-' | sort -V | tail -n 1 || true)"
    PLATFORM_JAR="${SDK_ROOT}/platforms/${LATEST_PLATFORM}/android.jar"
fi

# Validate required tools
for bin in javac zip keytool; do
    if ! command -v "${bin}" >/dev/null 2>&1; then
        echo "Error: '${bin}' not found in PATH." >&2
        exit 1
    fi
done

for tool in aapt2 d8 zipalign apksigner; do
    if [ ! -x "${BUILD_TOOLS}/${tool}" ]; then
        echo "Error: '${BUILD_TOOLS}/${tool}' not found." >&2
        exit 1
    fi
done

if [ ! -f "${PLATFORM_JAR}" ]; then
    echo "Error: '${PLATFORM_JAR}' not found." >&2
    exit 1
fi

# Clean & prepare build directories
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}/gen" "${BUILD_DIR}/classes" "${BUILD_DIR}/dex" "$(dirname "${OUT_APK}")"

# Signing config: use provided keystore or generate a temporary debug keystore
if [ -n "${KEYSTORE_PATH:-}" ]; then
    if [ ! -f "${KEYSTORE_PATH}" ]; then
        echo "Error: Keystore '${KEYSTORE_PATH}' not found." >&2
        exit 1
    fi
    if [ -z "${KEY_ALIAS:-}" ] || [ -z "${KEYSTORE_PASS:-}" ]; then
        echo "Error: KEY_ALIAS and KEYSTORE_PASS are required when using KEYSTORE_PATH." >&2
        exit 1
    fi
    KEY_PASS="${KEY_PASS:-${KEYSTORE_PASS}}"
    echo "Signing mode: release (${KEYSTORE_PATH}, alias: ${KEY_ALIAS})"
else
    KEYSTORE_PATH="${BUILD_DIR}/debug.keystore"
    KEY_ALIAS="androiddebugkey"
    KEYSTORE_PASS="android"
    KEY_PASS="android"
    echo "Signing mode: debug (temporary keystore at build/debug.keystore)"
    keytool -genkeypair \
        -keystore "${KEYSTORE_PATH}" \
        -alias "${KEY_ALIAS}" \
        -keyalg RSA \
        -keysize 2048 \
        -validity 10000 \
        -storepass "${KEYSTORE_PASS}" \
        -keypass "${KEY_PASS}" \
        -dname "CN=Android Debug, O=Android, C=US" \
        >/dev/null 2>&1
fi

# 1. Compile resources
"${BUILD_TOOLS}/aapt2" compile \
    --dir "${APP_DIR}/res" \
    -o "${BUILD_DIR}/compiled_res.zip"

# 2. Link resources & generate R.java + base APK
"${BUILD_TOOLS}/aapt2" link \
    -I "${PLATFORM_JAR}" \
    --manifest "${APP_DIR}/AndroidManifest.xml" \
    --java "${BUILD_DIR}/gen" \
    -o "${BUILD_DIR}/base.apk" \
    "${BUILD_DIR}/compiled_res.zip"

# 3. Compile Java sources (bytecode Java 8)
JAVA_FILES=()
while IFS= read -r -d '' file; do
    JAVA_FILES+=("${file}")
done < <(find "${BUILD_DIR}/gen" "${APP_DIR}/src" -name '*.java' -print0)

javac \
    --release 8 \
    -classpath "${PLATFORM_JAR}" \
    -d "${BUILD_DIR}/classes" \
    "${JAVA_FILES[@]}"

# 4. Convert .class files to classes.dex
CLASS_FILES=()
while IFS= read -r -d '' file; do
    CLASS_FILES+=("${file}")
done < <(find "${BUILD_DIR}/classes" -name '*.class' -print0)

"${BUILD_TOOLS}/d8" \
    --release \
    --min-api 4 \
    --lib "${PLATFORM_JAR}" \
    --output "${BUILD_DIR}/dex" \
    "${CLASS_FILES[@]}"

# 5. Package classes.dex into APK
cp "${BUILD_DIR}/base.apk" "${BUILD_DIR}/unaligned.apk"
(cd "${BUILD_DIR}/dex" && zip -q -u "${BUILD_DIR}/unaligned.apk" classes.dex)

# 6. Align APK
"${BUILD_TOOLS}/zipalign" -f -p 4 "${BUILD_DIR}/unaligned.apk" "${BUILD_DIR}/aligned.apk"

# 7. Sign APK (v1 + v2 + v3) via env vars so passwords do not appear in process args
export KEYSTORE_PASS KEY_PASS
"${BUILD_TOOLS}/apksigner" sign \
    --ks "${KEYSTORE_PATH}" \
    --ks-key-alias "${KEY_ALIAS}" \
    --ks-pass "env:KEYSTORE_PASS" \
    --key-pass "env:KEY_PASS" \
    --v1-signing-enabled true \
    --v2-signing-enabled true \
    --v3-signing-enabled true \
    --out "${OUT_APK}" \
    "${BUILD_DIR}/aligned.apk"

echo "Build complete: ${OUT_APK}"
