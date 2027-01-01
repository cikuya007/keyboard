# Keyboard

Lightweight Android Input Method (IME) without a virtual keyboard UI. Ideal when using a physical/external keyboard, remote control, or automation so the on-screen keyboard does not appear.

## Requirements

- **JDK 8+** (`javac` and `keytool` in `PATH`; compiles with `--release 8`)
- **Android SDK** with:
  - `build-tools` containing `aapt2`, `d8`, `zipalign`, and `apksigner`
  - `platforms/android-<api>/android.jar`
- `zip` utility in `PATH`
- `ANDROID_HOME` or `ANDROID_SDK_ROOT` set (auto-detected from common macOS/Linux paths if unset)

## Build

Run the build script to compile, align, and sign the APK:

```bash
./build.sh
```

Output: `dist/keyboard.apk`

Without a signing config, the script generates a temporary debug keystore at `build/debug.keystore`.

### Release Signing (Optional)

1. Copy the example config (gitignored):
   ```bash
   cp keystore.properties.example keystore.properties
   ```
2. Fill in `storeFile`, `keyAlias`, `storePassword`, and `keyPassword`.
3. Run `./build.sh`.

You can also pass signing config via environment variables: `KEYSTORE_PATH`, `KEY_ALIAS`, `KEYSTORE_PASS`, and `KEY_PASS`.

### Environment Variables

| Variable | Description |
|---|---|
| `OUT_APK` | Output APK path (default: `dist/keyboard.apk`) |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | Path to Android SDK |
| `BUILD_TOOLS_VERSION` | Specific build-tools version (default: latest installed) |
| `COMPILE_SDK` | Specific platform API level (default: latest installed) |

## Install via ADB

```bash
adb install -r dist/keyboard.apk
```
