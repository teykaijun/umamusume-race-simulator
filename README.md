<div align="center">

# 🏇 Uma Race Studio

**Test the Umamusume builds you trained in-game in a simulated shared-field race, then watch it as an animated 3D replay.**

[![Latest release](https://img.shields.io/github/v/release/teykaijun/umamusume-race-simulator?label=release)](https://github.com/teykaijun/umamusume-race-simulator/releases/latest)
[![License: GPL v3+](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-Windows%20%7C%20Android-informational)
![Godot 4.5.2](https://img.shields.io/badge/Godot-4.5.2-478cbf?logo=godotengine&logoColor=white)

[Download](#-download) · [Features](#-features) · [How to use](#-how-to-use) · [How it works](#-how-it-works) · [Building](#-building-from-source) · [Accuracy](#-accuracy-and-limitations) · [License](#-license)

<img src="docs/images/race-replay.png" alt="A 3D replay of a shared-field race at Tokyo 2,400 m" width="85%">

</div>

---

Uma Race Studio is a native **Windows and Android** app, built with **Godot 4.5**. It runs the community [Umalator](https://github.com/TheCing/uma-tools) race equations on your device through an embedded **QuickJS-NG** JavaScript runtime and adds a full **shared-field race model** on top. Runners share lanes, pass each other, get blocked, trigger position-dependent skills and compete for the finish.

You enter the stats, outfit, aptitudes and skills shown on your trained Uma. The app then simulates a race against the field you choose, or a paired A/B comparison over up to 1,000 samples, and replays the result on a reconstructed 3D course.

> [!IMPORTANT]
> **This is a community reconstruction, not Cygames' proprietary race engine.** Field interactions are based on published research and explicit approximations, and the exact current Global behaviour is unverified. Read [Accuracy and limitations](#-accuracy-and-limitations) before you use results competitively.

## 📥 Download

Get the latest builds from the **[Releases page](https://github.com/teykaijun/umamusume-race-simulator/releases/latest)**.

| Platform | File | Requirements |
| --- | --- | --- |
| **Windows** | `UmaRaceStudio-Windows-v0.9.0.zip` | Windows 10/11 64-bit; Vulkan or Direct3D 12 for the best look, OpenGL 3.3 at minimum |
| **Android** | `UmaRaceStudio-Android-v0.9.0.apk` | Android 7.0+ (API 24), ARM64 or ARMv7, Vulkan (OpenGL ES 3.0 fallback), landscape |
| **Source** | `UmaRaceStudio-Source-v0.9.0.zip` | Corresponding source for the GPL, including pinned upstream code |

Each release includes `SHA256SUMS.txt` for checking the downloads:

```powershell
Get-FileHash .\UmaRaceStudio-Windows-v0.9.0.zip -Algorithm SHA256
```

**Windows:** extract the whole ZIP and run `UmaRaceStudio.exe`. Keep `uma_js_runtime.windows.x86_64.dll` next to the EXE. The executable is unsigned, so SmartScreen may ask for confirmation (**More info → Run anyway**).

**Android:** copy the APK to your phone and open it. Allow installs from your file manager when prompted. The APK is development-signed for sideloading and is not a Play Store build. Installation and performance on physical devices have had limited testing.

You don't need an account or a browser. Races run offline. The internet is only used to check for and download skill-data updates.

## ✨ Features

### Racing and simulation
- **Shared-field races:** up to a full gate of runners share lateral positions, with passing, front and side blocking, pace-up and pace-down, position keeping, Spot Struggle, Dueling, Power Release and Stamina Contest (JP).
- **Paired build comparison:** an A/B test over 10–1,000 seeded samples. It reports win share, finish times, margin statistics (in *bashin*, where 1 length = 2.5 m), stamina survival and full-final-spurt rates.
- **Both regions:** separate **Global** and **Japanese** datasets and simulator bundles. That covers 986 Global skill definitions and 118 outfits, plus 2,213 JP definitions.
- **All 119 Global courses**, with ground condition, weather, season and time of day. Lane-change and running-wide travel costs come from measured course data.
- **Deterministic seeds:** replay the exact same race, or change one build and keep everything else fixed.

### Replay and analysis
- **Animated 3D replay** with original stylised runners on a course built from the real distance, straights, corners, direction and slopes.
- **Broadcast, chase and overview cameras**, 1×–N× speed, pause and seeking, and an EARLY/MID/LATE progress bar.
- **Results → Skill activations:** every activation's time, distance, course section, matched conditions and the nearby runner involved.
- **CSV and JSON export** of results.

### Builds and data
- **Build editor:** raw stats, outfit, stars, unique level, strategy, mood and three separate aptitude grades (distance, surface, strategy), plus a searchable skill picker that understands gold/white and evolution groups.
- **Career grade and rating:** a labelled estimate with a breakdown, or the value from your in-game profile.
- **Autosave** with verified writes and a backup. Named **Scenarios** and a reusable **Saved Uma builds** library. Import and export via file or copy/paste JSON on any device.
- **Safe skill-data updates:** JSON-only data packs. They are checked against the installed solver's fixed inputs and validated through the native runtime before they're applied. No remote code is ever loaded.

<p align="center">
  <img src="docs/images/setup-desktop.png" alt="Build editor and race field on Windows" width="49%">
  <img src="docs/images/results.png" alt="Race results with skill activations and CSV export" width="49%">
</p>

## 🎮 How to use

1. **RACE tab:** pick **Global** or **Japanese**, then the course, ground, weather, season and time of day. The active skill-data revision appears under **Skill data**.
2. **BUILDS tab:** enter the **raw** Speed, Stamina, Power, Guts and Wit values shown in-game. Don't halve values above 1200 or apply mood yourself.
3. Choose the exact **outfit**, **stars**, **unique level**, **strategy**, **mood** and the **three aptitude grades**.
4. Search for and add the **skills** the Uma has learned. Choosing an outfit adds its native unique. Inherited uniques have separate IDs.
5. Set the **field size** and edit each entrant. Extra runners are clearly named sample opponents, so replace them with the builds you want to test against.
6. Press **Start race** for a shared-field race, or **Compare builds** for a paired batch between the first two builds. Start with about 50 samples on a phone.
7. Open **Results** for standings, margins and **Skill activations**. **Check setup** lists problems across all entrants.

> A positive margin in paired comparisons favours **Build B**. The "ahead" percentage is a paired result under your assumptions. It is **not** a Champions Meeting win probability.

### Controls

| Action | Windows | Android |
| --- | --- | --- |
| Start / pause / resume | <kbd>Space</kbd> or button | Button |
| Switch camera (broadcast, chase, overview) | <kbd>C</kbd> | Camera button |
| Replay the last setup and seed | <kbd>R</kbd> | Replay button |
| Close panel / pause | <kbd>Esc</kbd> | Buttons |
| Follow a runner | Click its standings row | Tap its row |

### Where your data lives

Setup, scenarios (`user://scenarios`), saved builds (`user://uma-builds`) and exports are stored in the app's user folder. On Windows that is `%APPDATA%\Godot\app_userdata\Uma Race Studio`. On Android it is app-private storage, which is **deleted when you uninstall or clear app data**, so export anything important first.

## 🧠 How it works

```
┌──────────────────────── Godot 4.5 app (GDScript) ────────────────────────┐
│  UI · build editor · scenarios · 3D race world · replay · results        │
│        │                                                    ▲            │
│        ▼ JSON request                                       │ JSON trace │
│  ┌──────────────── UmaJsRuntime (C GDExtension) ─────────────────────┐   │
│  │  QuickJS-NG 0.17.0 · sandboxed (no file/OS/network) · timeouts     │   │
│  │  ┌───────────────── umalator_global.js / umalator_jp.js ───────┐  │   │
│  │  │  Pinned Umalator v2 equations (uma-tools @ 57afc50)          │  │   │
│  │  │  + reviewed build-time corrections (simulation/patches)      │  │   │
│  │  │  + shared-field model (field_race.ts, triggers, effects…)    │  │   │
│  │  └──────────────────────────────────────────────────────────────┘  │   │
│  └────────────────────────────────────────────────────────────────────┘   │
└───────────────────────────────────────────────────────────────────────────┘
```

- **`simulation/`** — TypeScript bridge and field-race model, bundled with esbuild into one self-contained JS file per region. `build-manifest.json` records input and output hashes. Export refuses to package stale bundles.
- **`third_party/umalator/`** — upstream GPL source, byte-identical to the pinned commit and verified by `simulation/verify_vendor.mjs`. Corrections are applied only at bundle time, with hash checks.
- **`native/`** — a C GDExtension around QuickJS-NG with no C++ runtime dependency. It's built for Windows x86_64 and Android ARM64/ARMv7. Each instance gets its own runtime, a 512 MiB limit and a configurable timeout.
- **`scripts/`** — the Godot app: UI (`main.gd`), race world and runner visuals, course geometry, persistence stores, rating calculator and the skill-update service.
- **`data/`** — skill and outfit catalogs, update baselines and rating tables for each region.
- **`tests/`, `simulation/test_*.mjs`** — Godot headless suites and Node suites, with golden fixtures that check the native runtime against V8 reference output.
- **`tools/`** — PowerShell build, test and packaging scripts, plus Python and Node data exporters.
- **`docs/`** — research notes, accuracy audits and the changelog.

### Project layout

```
assets/        App icons
data/          Regional skill catalogs, update baselines, rating tables
docs/          Accuracy audits, mechanics research, BUILDING.md, CHANGELOG.md
native/        QuickJS-NG GDExtension (src/, vendor/, prebuilt bin/, tests/)
scripts/       GDScript application code
simulation/    TypeScript/JS simulator bridge, field model, patches, Node tests
tests/         Godot headless test suites and golden fixtures
third_party/   Pinned upstream Umalator source and all third-party licenses
tools/         Setup, build, test, packaging and data-export scripts
```

## 🛠 Building from source

The full guide is in **[docs/BUILDING.md](docs/BUILDING.md)**. Quick start on Windows (PowerShell):

```powershell
# 1. Download Godot 4.5.2 + export templates into .tools/ (SHA-512 verified, ~1.4 GB)
.\tools\setup.ps1

# 2. (Optional) rebuild the native QuickJS bridge (downloads Android NDK r29 + LLVM-MinGW)
.\tools\build-native.ps1 -Setup

# 3. (Optional) rebuild the simulator bundles — needs Node.js 22+
cd simulation; npm ci; npm run build; cd ..

# 4. Export
.\tools\build.ps1 -Target windows
.\tools\build.ps1 -Target android -AndroidSdkPath '<sdk>' -JavaSdkPath '<jdk17+>'
```

Prebuilt native libraries (`native/bin`) and simulator bundles (`simulation/umalator_*.js`) are committed, so step 4 works without steps 2 and 3. All downloaded toolchains stay in the git-ignored `.tools/` folder, and the scripts change no global settings.

**Android signing:** the build script creates a local development keystore in `.tools/keys/debug.keystore`. Keep it if you want later sideloaded builds to install as updates. A Play Store release would need a separate release key and an AAB/Gradle export.

### Running tests

```powershell
.\tools\test.ps1                 # everything: native, simulation, field, stores, app, visual, updates
.\tools\test.ps1 -Suite field    # shared-field model vs. V8 fixtures + app controls
.\tools\test.ps1 -Suite store -TouchUI -TestSize 1280x720
cd simulation; npm test          # Node-side simulator and bridge tests
```

## 📏 Accuracy and limitations

- The engine is the **community Umalator v2** model with documented corrections, not the official game code.
- Shared-field mechanics (blocking, lane choice, pressure skills and so on) are **reconstructions** from historical research and recorded Global races. See the [recorded race comparison](docs/RECORDED-RACE-COMPARISON.md).
- Course bend shapes and scenery are **reconstructed**. Exact lane-dependent curved-path distance is not modelled in the replay.
- Some JP rows use fixed estimates, and a few NPC-only skills keep ownership restrictions. See the [JP coverage notes](docs/JP-RACE-UPDATE-2026-12.md).
- The career-rating **estimate** is separate from the race calculation and can differ from the in-game score.
- Testing of the Android build on physical devices, including file-provider behaviour, has been limited.

More detail:
[Accuracy](docs/ACCURACY.md) ·
[Field race mechanics](docs/FIELD-RACE-MECHANICS.md) ·
[Global fidelity audit](docs/GLOBAL-FIDELITY-AUDIT.md) ·
[Regional traffic audit](docs/REGIONAL-TRAFFIC-AUDIT.md) ·
[Skill coverage](docs/SKILL-COVERAGE.md) ·
[Build rating](docs/BUILD-RATING.md) ·
[Power Release](docs/POWER-RELEASE.md)

## 📝 Changelog

See **[docs/CHANGELOG.md](docs/CHANGELOG.md)**. Highlights of **v0.9.0**:

- Redesigned original anime-style runners, venue and replay camera, with stronger running animation.
- New renderers: Forward+ on Windows and Mobile (Vulkan) on Android, falling back to OpenGL automatically.
- **VRoid / VRM characters:** give any runner a VRM model (**Builds → Look**). A CC0 sample runner is bundled, and you can import your own.
- The Rushed lottery now rounds its chance the way the game does.

## 🤝 Contributing

Bug reports, accuracy evidence (recorded races, master-data references) and pull requests are welcome.

- Open an issue with your scenario JSON (**Scenarios → Export current JSON…**) and the app version, so the race can be reproduced with the same seed.
- Run `.\tools\test.ps1` and `npm test` in `simulation/` before you submit changes to the simulator.
- Never edit files in `third_party/umalator/`. Add guarded corrections in `simulation/patches/` instead.

## ⚖️ License

Uma Race Studio is free software under the **[GNU General Public License v3.0 or later](LICENSE)**. That's required because it builds on the GPL-licensed [Umalator / uma-tools](https://github.com/TheCing/uma-tools).

Third-party components keep their own licenses. Their notices are in [`third_party/`](third_party/README.md):

| Component | License |
| --- | --- |
| Umalator / uma-tools (pinned `57afc50`) | GPL-3.0 |
| Godot Engine 4.5.2 | MIT (+ bundled notices in `GODOT-COPYRIGHT.txt`) |
| QuickJS-NG 0.17.0 | MIT |
| Kachi's race simulator (reference values) | MIT |
| Immutable.js 5.0.3, Prando 6.0.1, esbuild | MIT |
| LLVM compiler runtime / MinGW-w64 | Apache-2.0 WITH LLVM-exception / ZPL & public domain |

If you redistribute builds, keep the license files and offer the corresponding source. Each release includes a source ZIP for that purpose.

## ⚠️ Disclaimer

This is an unofficial fan project. It has **no affiliation with Cygames**, the Umamusume: Pretty Derby franchise, or the Umalator maintainers. *Umamusume: Pretty Derby* and all related names and trademarks belong to their respective owners. The app bundles **no official character models, portraits, music, voices or other game assets**. Runners are original stylised figures.

## 🙏 Acknowledgements

- [TheCing / uma-tools (Umalator)](https://github.com/TheCing/uma-tools) for the race equations this app is built on
- [daftuyda / GlobalSim](https://github.com/daftuyda/GlobalSim) for recorded Global races and course geometry measurements
- Kachi's race simulator for the Global Power Release and spurt references
- The [Godot Engine](https://godotengine.org/) and [QuickJS-NG](https://github.com/quickjs-ng/quickjs) projects
- The Umamusume community researchers whose mechanics notes are cited in `docs/`
