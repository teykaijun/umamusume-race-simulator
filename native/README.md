# Native JavaScript runtime

`UmaJsRuntime` is a Godot 4.5 GDExtension backed by QuickJS-NG **v0.17.0**.
It executes the simulator's bundled JavaScript directly, including the separately
reviewed build-time corrections listed in `simulation/build-manifest.json`. It has
no file, OS, process, module-loader or network bindings. Each RefCounted instance
has an independent runtime, globals and a mutex. Calls may move between threads
serially; different instances may run concurrently.

API:

- `initialize(source: String) -> bool`: replace context and evaluate source.
  Its unused completion value is discarded without calling JavaScript `toString`.
- `evaluate(expression: String) -> String`: evaluate synchronously and return
  JavaScript's string representation. Use `JSON.stringify(...)` for data.
- `get_last_error() -> String`: details of the last error; empty after success.
- `reset()`: replace context with an empty one.
- `set_timeout_seconds(seconds: float)`: 0.01–3600 seconds per evaluation;
  default 60 seconds. Each instance has a 512 MiB allocation limit.
- `cancel()`: thread-safe and lock-free. Interrupts the evaluation running on
  another thread, which then fails with a "cancelled" error. Cancellation
  stays in effect, so later `initialize`/`evaluate` calls also fail, until
  `reset()`. A cancel issued before evaluation starts is therefore not lost.

An empty string can be a valid result; check `get_last_error()` to distinguish
failure. Promises are rejected; the bridge is intentionally synchronous. Always
use JSON for embedded NUL characters, which Godot's String UTF-8 parser truncates.
Godot's raw C ABI is used, with no Godot C++ bindings or C++ runtime dependency.

## Rebuild

From the project directory in PowerShell:

```powershell
.\tools\build-native.ps1 -Setup
```

This downloads official portable Android NDK r29 and LLVM-MinGW 20260922 archives
into `.tools` and verifies their pinned checksums. NDK Clang 21 compiles every
target; Windows uses the MinGW headers, static startup/runtime libraries, and
Universal C Runtime imports. No global compiler configuration is changed.
Use `-Target windows` or `-Target android` for a subset. Android libraries target
API 24 and 16 KiB page alignment. Floating-point fast-math is not enabled.
Each successful build records source and binary hashes in `build-manifests`.
The app exporter checks those hashes and rejects stale or modified libraries.

After the Godot project has been imported, run `native/tests/test_runtime.gd`
with Godot's `--headless --path . --script` flags. The test covers typed and
dynamic calls, JSON/Unicode, errors, context reset/isolation, timeouts, recovery,
serial thread migration and concurrent independent instances.
`native/tests/test_release_tools.ps1` checks the release guards for error logs,
missing manifests, changed source and altered binaries without exporting an app.

Windows exports require the DLL alongside the executable (Godot copies it).
Android exports embed the matching `.so` files in the APK. Tests on Windows do
not establish Android device behavior; Android needs a real-device smoke test.

## Upstream sources and licenses

The bridge is GPL-3.0-or-later, like the app. Vendored files keep upstream notices:

- QuickJS-NG v0.17.0: https://github.com/quickjs-ng/quickjs/releases/tag/v0.17.0
  — MIT license, `vendor/quickjs/LICENSE`. The official `quickjs-amalgam.zip`
  SHA-256 is `a0955463c74809173a253ff87365095e6972e8b171cfb6aa8a1e781adf35cfeb`.
- Godot 4.5.2 `gdextension_interface.h`: https://github.com/godotengine/godot/blob/4.5.2-stable/core/extension/gdextension_interface.h
  — MIT license in the header.
- Android NDK r29: https://github.com/android/ndk/wiki/Unsupported-Downloads
- LLVM-MinGW 20260922: https://github.com/mstorsjo/llvm-mingw/releases/tag/20260922

Toolchains are not included in application packages. Static compiler/runtime
components are covered by the LLVM and MinGW notices in `third_party`.
The source package includes the bridge and QuickJS sources needed to
rebuild the native libraries. Engine/reference parity is tested separately by
the application's simulation tests; this bridge does not replace those checks.
