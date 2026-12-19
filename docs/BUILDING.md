# Building Uma Race Studio

Version **0.9.0** uses **Godot 4.5.2 stable**, GDScript and a native QuickJS-NG
0.17.0 bridge. It renders with Forward+ on Windows and Mobile on Android, with
automatic fallback to Compatibility (see [Renderers](#renderers)), and loads VRM characters with the vendored `addons/`
(see [Character models](CHARACTER-MODELS.md)). Windows and Android execute the same pinned
upstream Umalator JavaScript engine bundles. The Windows package contains an EXE
with embedded game resources plus its required native DLL. Android is a
development signed APK for sideloading.

## Build on Windows

Open PowerShell in the project folder. The tooling stays under `.tools/` and does
not install Godot or alter your global editor settings.

```powershell
.\tools\setup.ps1
.\tools\build-native.ps1 -Setup
.\tools\build.ps1 -Target windows
```

Setup downloads the engine and export templates from the official Godot 4.5.2
GitHub release and verifies downloaded archives against its SHA-512 manifest.
A fresh Godot setup downloads about 1.4 GB; existing local tools are reused.
Native setup downloads pinned official Android NDK r29 and LLVM-MinGW 20260922
archives (about 1 GB combined) into `.tools/native`. NDK Clang compiles Windows
with MinGW headers/static libraries and compiles Android for ARM64 and ARMv7.
There is no global compiler installation or C++ dependency. Read
`native/README.md` for API behavior, licenses, exact pins and rebuild details.

The native compiler records source and binary SHA-256 hashes in
`native/build-manifests`. Export validates them before launching Godot, including
the host Windows DLL during Android exports. After native C/header or compiler
flag changes, rebuild with `tools/build-native.ps1 -Target all`. A successful
Godot exit code is also checked against its log; script or resource errors stop
the build instead of producing a misleading successful release.

The deliverable is `builds/UmaRaceStudio-Windows-v0.9.0.zip`. Keep its EXE,
`uma_js_runtime.windows.x86_64.dll`, licenses and documentation together.
Windows 64-bit and an OpenGL 3.3
capable graphics driver are required. No separate Godot installation is needed
to play the exported app.

## Build for Android

Install a JDK 17 or newer and the Android SDK. For the included non-Gradle APK
export, the necessary SDK components are `platform-tools` and
`build-tools;35.0.0`. Android Studio can install these. No Android source build,
Gradle project is needed for this project's standard APK templates. The NDK
used to build the JavaScript bridge is supplied by `build-native.ps1 -Setup`.

```powershell
.\tools\build.ps1 -Target android `
    -AndroidSdkPath 'C:\Users\you\AppData\Local\Android\Sdk' `
    -JavaSdkPath 'C:\Program Files\Java\jdk-17'
```

Use `-Target all` to build both platforms. The script automatically finds a
project-local `.tools/android-sdk` first, then `ANDROID_HOME`, `ANDROID_SDK_ROOT`,
or the usual Android Studio SDK directory. It finds Java through `JAVA_HOME` or
common Android Studio/JDK installation paths. Explicit parameters take priority.

Build logs are written to `builds/build-reports`. Build and test scripts scope
Godot's Windows user-data directory to `.tools/test-user-data` for their child
processes and restore the environment afterwards. Normal gameplay still uses
the usual per-user application folder.

The deliverable is `builds/android/UmaRaceStudio.apk`:

- Package: `app.umaracestudio.simulator`
- Minimum Android 7.0 / API 24; target API 35
- ARM64 and ARMv7 native libraries; OpenGL ES 3.0 capable device
- Landscape display
- Local development signature, generated in `.tools/keys/debug.keystore`

Transfer the APK to an Android device and open it, allowing installation from
the app used to open the file when Android prompts. Alternatively, with a device
authorized for USB debugging:

```powershell
adb install -r .\builds\android\UmaRaceStudio.apk
```

The development key must stay the same to install a later build as an update.
Back it up if keeping a long-lived sideload installation. Play Store publication
requires a separate release-signing key and AAB/Gradle export configuration; the
included APK is a playable development build.

## Checks

Career ratings and saved in-game values were introduced in v0.7.4. Run `tools/test.ps1 -Suite store` to check rating calculations, grade boundaries, stale values, JSON persistence and race-trace independence. Add `-TouchUI -TestSize 1280x720` for the touch layout. The [rating data guide](BUILD-RATING.md) records the table sources and regeneration steps.

Version 0.8.3 changes both regional simulation bundles. After rebuilding them, run the skill census against each release bundle and verify the packages with the same version.

The Global course travel metrics are checked in. To reproduce them, use the numeric JSON files from GlobalSim’s `data/course_geometry` directory and the complete Git tree JSON for revision `80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1`. Run `python tools/export-course-traffic.py path/to/course_geometry path/to/tree.json`. The exporter checks the course identity and blob hash for every Global catalog entry. [Pinned course measurements](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/data/course_geometry)

```powershell
node simulation/test_field_coverage.mjs --region global --output builds/skill-coverage/execution-global-v0.8.3.json
node simulation/test_field_coverage.mjs --region jp --output builds/skill-coverage/execution-jp-v0.8.3.json
python tools/verify-release-payload.py 0.9.0 0.8.3
```

The scenario file picker uses Godot's [FileDialog API](https://docs.godotengine.org/en/4.5/classes/class_filedialog.html). Android 10+ native selection returns local paths in the 4.5 implementation; named private saves and JSON copy/paste work independently of that picker. No broad external-storage permission is requested. Physical Android file-provider behavior needs device testing.

The v0.7.0 regional and traffic review is documented in [REGIONAL-TRAFFIC-AUDIT.md](REGIONAL-TRAFFIC-AUDIT.md). Run `node simulation/test_regional_field.mjs`, plus the normal source/native suites. `node simulation/test_field_coverage.mjs --region jp --output builds/skill-coverage/execution-jp-v0.7.0.json` audits every bundled JP definition; omit the region argument for Global. The JP exporter reproduces `simulation/field_jp_data.json` from a hash-pinned public archived database, with missing rows kept explicit. It never rewrites vendored tables. Windows startup and all 3,032,755 packaged native field checks pass on this host. Both exports and Android package checks pass; physical Android execution is untested.

The source archive includes the pinned upstream GPL source, built JS bundles,
bridge sources, QuickJS amalgamation, fixtures, and build inputs. To regenerate
the JavaScript bundles, install Node.js 22+, then run `npm ci` and `npm run build`
in `simulation`. `node simulation/test_bridge.mjs` runs bridge tests under Node;
`--write-golden` intentionally regenerates V8 reference fixtures and should be
used only when deliberately updating the pinned simulator integration.

The December update pins upstream commit
`57afc500ac3522d8f781506a21ebf860d07b830f`. The original files in
`third_party/umalator` remain byte-identical and are verified with
`node simulation/verify_vendor.mjs`. Reviewed local corrections are applied by
`simulation/patches/global-fidelity.mjs` while bundling; each correction checks
the original source hash and exact replacement before it can run. Preserve these
patch inputs with the source archive, and rebuild both bundles after editing them.
Use `node tools/generate-catalog.mjs` after an intentional upstream data update.
The guarded course correction is in `simulation/course_corrections.mjs`. Read
`docs/ACTIVATION-TRACK-AUDIT.md` for current evidence and remaining limits.

Bundling also writes `simulation/build-manifest.json`, recording input and output
hashes and the applied corrections. Export and packaging reject missing manifests,
changed simulator sources, changed bundles, or newly added runtime modules until
the bundles are rebuilt. This keeps the shipped JavaScript tied to its source ZIP.

```powershell
# Run native bridge, paired/field parity, persistence, both app modes and visuals.
.\tools\test.ps1

# Check the field model against V8 fixtures, its playback and its app controls.
.\tools\test.ps1 -Suite field

# Check pose determinism, ground clearance, camera framing, pause and seeking.
.\tools\test.ps1 -Suite visual

# Check export-log and stale-native-binary guards without exporting a game.
.\native\tests\test_release_tools.ps1

# Exercise touch layout at a phone-sized landscape viewport.
.\tools\test.ps1 -Suite app -TouchUI -TestSize 1280x720

# Check the packaged Windows app startup and Android APK structure/signature.
.\tools\smoke.ps1

# Check one platform only.
.\tools\smoke.ps1 -Target windows
.\tools\smoke.ps1 -Target android

# Bundle Windows + source ZIPs, notices, quick start, and SHA256SUMS.txt.
.\tools\package.ps1
```

The Windows smoke check runs 120 headless frames and fails on script/runtime
errors. It redirects `APPDATA` only during the child process, keeping `user://`
save files and logs under `.tools/test-user-data`. Godot has no `--user-data-dir`
flag in this version. Android checks validate signing, package name, SDK levels,
launcher activity, and both ARM libraries. These checks do not claim that touch
interaction or GPU rendering has been tested on a physical Android device.

The `field` suite compares native QuickJS output with the reviewed V8 fixture in
`tests/field_golden.json`, checks trace invariants and full-roster playback, then
exercises the field app controls. The `app` suite retains the paired UI checks and
also runs the field UI checks. These tests establish consistency of the documented
community model; they do not establish exact official-game behavior. To validate
an exported executable, the field parity script accepts
`-- --field-fixture=<absolute fixture path>`.

The v0.9.0 packages were exported with the official Godot 4.5.2 Linux editor and
the official, SHA-512 checked export templates, through the same build-common
checks and `tools/package.ps1` under PowerShell 7.6. Godot on Linux cannot load
the Windows/Android-only extension in the editor. It logs that it found no
`linux.x86_64` library, and only that message was allowed in the build logs.
The extension file and native libraries ship unchanged. The APK passes v2/v3
signature, 16 KiB alignment, package, SDK, ABI and Vulkan-feature checks. The
game pack inside the EXE starts under Forward+ without script errors. The EXE
itself was not launched on Windows, and no physical Android device was tested.

For v0.6.1, native source-mode checks pass 2,429,725 field and 221,358 paired
checks with zero numerical discrepancy. Both exports completed and Android
signature, data/native hashes and alignment checks pass. Windows Application
Control blocks normal launch of the unchanged final EXE on this host, so its
packaged startup and parity run remain unverified. Physical Android execution
also remains untested. See [the current audit](ACTIVATION-TRACK-AUDIT.md) for
additional checks and the review gallery.

Historically, for v0.6.0 on this Windows host, both exports completed. The Windows executable
passed startup and 2,425,755 field parity and playback invariant checks with zero
numerical discrepancy. Android v2/v3 signatures, ARM64/ARMv7 libraries and 16 KiB
alignment passed; all eight bundled JS/catalog/update-baseline and native-library
hashes match the source inputs. Both export receipts match their final inputs and
outputs. Physical Android execution remains untested. See [the coverage
audit](SKILL-COVERAGE.md) for the skill execution census and save/restart checks.

The visual suite runs headless by default. Its world fixture also supports a
rendered run for projection review. On this Windows/OpenGL driver, destroying
four separate test skies reports four texture-cleanup warnings after its 4,272
checks pass. Normal application review captures did not show those warnings;
this is recorded rather than suppressed. The runner suite checks 255 pose,
ground-clearance and replay invariants. These are presentation tests, not a new
claim of official-game calculation parity.

## Renderers

`project.godot` selects **Forward+** for desktop (`rendering_device/driver.windows`
is Vulkan, with `fallback_to_d3d12`) and **Mobile** for Android. Both keep
`fallback_to_opengl3`, so a device whose Vulkan driver is missing or fails to
start runs the Compatibility renderer instead (Android also checks Vulkan 1.0.3
support before starting). The Android exporter adds a required
`android.hardware.vulkan.version` feature to the manifest. Google Play would hide
the app from devices without Vulkan, but Android does not enforce `uses-feature`
when an APK is sideloaded, so those devices still install it and use the fallback.

The Windows package ships only the executable and the native runtime DLL, not
the ANGLE libraries. If Vulkan and Direct3D 12 both fail, the Compatibility
fallback therefore runs on the native OpenGL driver, as v0.8.4 did. Custom shaders read
`OUTPUT_IS_SRGB` to convert sRGB colours for linear lighting, and
`race_world.gd` adjusts ambient, sun and saturation when
`RenderingServer.get_current_rendering_method()` is not `gl_compatibility`.

To force the Compatibility renderer for testing or on a problematic device, run
the editor or game with `--rendering-method gl_compatibility`. For an exported
Android build, set `rendering/renderer/rendering_method.mobile` to
`gl_compatibility` before exporting.

Captures in this environment were made with Mesa lavapipe (software Vulkan) under
Xvfb. Physical Windows GPUs and Android phones have not been tested with the new
renderers.

## Skill data updates

The December 5, 2026 review verified 986 available Global definitions against
the race data in the installed Global master. The December 2 TheCing snapshot
and the December 4 alpha123 Global export contain the same 986 skill IDs. To
reproduce the supplemental cooldown and rating exports, stage the read-only
database with SHA-256 `730992e1dd656e4e220f5ea08fe9774fbd6a6dbec1006c39e7b02bbd02710f9d`
at `.tools/review-2026-12-05/global-730992e1.mdb`, then run
`python tools/export-field-cooldowns.py`, `node tools/generate-catalog.mjs`,
and `python tools/export-build-rating-data.py`. The live game database stays
outside the release. [TheCing snapshot](https://github.com/TheCing/uma-tools/blob/57afc500ac3522d8f781506a21ebf860d07b830f/umalator-global/global-master-snapshot.json)
and [December 4 Global export](https://github.com/alpha123/uma-tools/commit/b6d960efaf4119f968c3bd0ebd987bb5654f6c3c).

The app may fetch JSON skill definitions, names, metadata, outfits and availability
from an immutable upstream commit. It does not fetch JavaScript, native code or
solver implementations. Before a compatible pack can activate, the Git tree must
match all 29 fixed solver, course, exporter and master-snapshot inputs from the packaged baseline, and the native bridge
must validate the data and rebuild its catalog. Changed solver/condition/course
inputs require a new app build. Android therefore requests Internet access;
existing bundled data remains usable offline.

For a maintainer update, use the staged command below. It downloads only the
31 vendored paths and eight exporter or snapshot fingerprints, verifies every file against its Git blob and SHA-256,
and writes a review report without replacing installed files.

```powershell
node tools/update-game-data.mjs --ref master
# Review builds/data-updates/<resolved-commit>/review.json and staged vendor files.
node tools/update-game-data.mjs --apply <reviewed-40-character-commit>
node tools/test-update-game-data.mjs
```

Use `--ref <40-character-commit>` to reproduce the exact same download. Applying
requires local simulation dependencies and configured Godot/native tools (or
`GODOT_PATH`). It checks the three existing patch preconditions, rebuilds catalogs,
update baselines and bundles, then runs Node and native reference suites. A failed
apply restores vendor, provenance, catalogs, baselines and bundles from its local
backup. Numerical fixtures are never automatically rewritten. If upstream changes
a patched solver or reference results, review that change separately before
attempting an update; do not bypass the checks.

`simulation/catalog_builder.mjs` is the pure shared catalog implementation used
by the generator and native runtime. `data/skill-update-baseline_*.json` contains
raw regional tables and the fixed engine Git blob hashes. In v0.4.0 the pinned
vendor files were normalized from Windows checkout line endings to the exact Git
blob bytes at the same commit; all text and parsed data were unchanged. Provenance
now records both raw SHA-256 and Git blob hashes. Build-time corrections remain
separate and hash checked.

## Animation review captures

For v0.7.0 use `tools/capture-regional-review.gd` with `-- --review-dir=<absolute directory>` and optional `--touch-ui`. It records six screens per layout from JP and Global field races with normal Wit checks, plus settings and real events. The gallery is `builds/regional-review-v0.7.0/review.html`. Touch captures use Windows.

The motion tool records the actual application at 1x playback, using labelled
example builds and a fixed seed. It captures 96 frames over four seconds at
24 fps and encodes a 960x600 GIF with an intentional end-to-start cut. It needs
an existing Python installation with Pillow; no dependencies are installed.
Pass `-PythonPath` if the appropriate Python is not on PATH.

```powershell
# Current source preview; originals and metadata stay under builds.
.\tools\capture-motion.ps1 -Camera broadcast -OutputDirectory builds/motion-review/broadcast
.\tools\capture-motion.ps1 -Camera chase -OutputDirectory builds/motion-review/chase

# Reproduce a final preview from the exported Windows executable.
.\tools\capture-motion.ps1 -Camera chase -ExportedExe builds/windows/UmaRaceStudio.exe -OutputDirectory builds/motion-v0.5.0/chase
```

`tools/capture-review.gd` records ten static app screens per layout. Run it using
Godot or the exported Windows executable with `--script` and then
`-- --review-dir=<absolute output directory>`. Add `--touch-ui` for the 1280x720
touch layout. These Windows-rendered touch captures are not Android device tests.

For the current v0.6.1 activation and course review, use
`tools/capture-verification-review.gd` with those arguments. It records nine
screens per layout and a full evidence manifest with exact settings and events.
Normal Wit checks remain enabled. The generated gallery is
`builds/verification-v0.6.1/review.html`; desktop and touch captures are rendered
on Windows. It includes Tokyo passing/corner activations, straight-only Niigata
and Nakayama course geometry.

For historical v0.6.0 skill and save review, use `tools/capture-skills-review.gd` with the same
arguments. It uses an isolated saved setup, recreates the application, checks all
restored fields and records ten screenshots including actual Shooting Star
activation. The scenario uses a fixed seed and disabled activation lottery to
make the regression repeatable. Generated metadata records the actual activation
times; it does not manufacture a skill visual.

To import/check project resources directly:

```powershell
& .\.tools\godot\Godot_v4.5.2-stable_win64_console.exe --headless --path . --editor --import
```

The Android project setting `rendering/textures/vram_compression/import_etc2_astc`
must remain enabled for Android export validation. Min/target SDK overrides in
the preset remain empty because non-Gradle templates use their built-in values.

## Export and licensing details

`export_presets.cfg` points to local templates and excludes development tools,
tests, documentation, and prior builds from the game package. Godot notices are
included in the package and copied beside each output. The source notices live
in `third_party/GODOT-LICENSE.txt` and `third_party/GODOT-COPYRIGHT.txt`.
The app is GPL-3.0-or-later; redistribute its complete corresponding source ZIP
alongside the binaries. QuickJS-NG's MIT notice is included as
`third_party/QUICKJS-NG-LICENSE.txt`; its original source notice is also preserved.
The Windows ZIP must retain the native DLL. Both Android shared libraries are
embedded automatically through `native/uma_js_runtime.gdextension`.
Archives and checksum manifests are versioned; older archives remain intact when
packaging v0.7.1. Windows packages use an explicit file allowlist to exclude loose
debug files or crash dumps from the export directory.

Successful exports write versioned build information and source/output hashes to
`builds/build-reports/windows-receipt.json` and `android-receipt.json`. Packaging
requires matching receipts for both platforms, so an old EXE or APK cannot be
relabeled with a new release number or paired with changed runtime source/data.
Re-run `tools/build.ps1 -Target all` after runtime changes. Documentation-only
corrections can still be packaged without rebuilding the app.

References:

- [Official Godot 4.5.2 release](https://github.com/godotengine/godot-builds/releases/tag/4.5.2-stable)
- [Godot Android export documentation](https://docs.godotengine.org/en/4.5/tutorials/export/exporting_for_android.html)
- [Godot license](https://godotengine.org/license/)
