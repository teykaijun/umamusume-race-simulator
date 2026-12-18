# Third-party notices

Uma Race Studio is distributed under GPL-3.0-or-later and includes the
following components. Keep the accompanying source ZIP with binary distributions.

- **Umalator / uma-tools**: pinned upstream GPL source is in `umalator/`, with
  its original `LICENSE`. The application executes its Global and Japanese
  simulator code through generated JavaScript bundles. Original source remains
  byte-identical to commit `57afc500ac3522d8f781506a21ebf860d07b830f`;
  reviewed build-time corrections live separately in `simulation/patches/`.
  `docs/ACCURACY.md`, `docs/GLOBAL-FIDELITY-AUDIT.md`, and the data provenance
  files describe the revision, corrections, evidence, and scope.
  `line-ending-normalization-v0.4.0.json` records the old checkout and canonical
  Git blob hashes; normalization changed line endings only, not source content.
- **Kachi's race simulator** supplied the Global reference for conserved power and spurt eligibility. Revision `83b3ae13f54fceecbc69e45347176986e3cf074a` carries the MIT terms included in `KACHI-RACE-SIMULATOR-LICENSE.txt`.
- **GlobalSim measurements** supply the recorded Global races and the numeric course observations used to derive Studio's offline travel profiles. The source package includes the metric exporter and the comparison results. [Pinned course observations](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/data/course_geometry) · [Replay observations](https://github.com/daftuyda/GlobalSim/tree/80b54cacf174b54ff6f7ca27ee7f88b5856c0bd1/tests/fixtures/accuracy)
- **QuickJS-NG 0.17.0**: MIT license in `QUICKJS-NG-LICENSE.txt` and the original
  `native/vendor/quickjs/LICENSE`. Its amalgamated sources ship in the source ZIP.
  The Windows DLL and Android libraries embed this runtime. Rebuild instructions
  and official source archive checksum are in `native/README.md`.
- **Godot Engine 4.5.2 stable**: MIT license and third-party notices below.
- **godot-vrm (V-Sekai)**: `addons/vrm/` and `addons/Godot-MToon-Shader/` are
  unmodified copies from https://github.com/V-Sekai/godot-vrm at commit
  `e15199f` (2026-07-08), used to load VRM / VRoid character models at runtime.
  MIT licenses are kept in each folder and copied as `GODOT-VRM-LICENSE.txt` and
  `GODOT-MTOON-SHADER-LICENSE.txt`. The repository's separately licensed sample
  models were not copied.
- **Sample VRM runner**: `assets/models/vrm/sample_runner.vrm` is the CC0 VRoid
  sample avatar by pixiv Inc. / VRoid Project with resized textures; provenance
  and checksums are in `assets/models/vrm/README.md`.
- **LLVM compiler runtime / MinGW-w64**: native bridge builds link static
  compiler/startup support. Original notices are in `LLVM-RUNTIME-LICENSE.txt`,
  `MINGW-RUNTIME-LICENSE.txt` and `MINGW-W64-LICENSE.txt`.
- **Immutable.js 5.0.3 / Prando 6.0.1**: MIT notices in
  `IMMUTABLE-LICENSE.txt` and `PRANDO-LICENSE.txt`; both are bundled into the
  reference simulator JavaScript. `UMALATOR-LICENSE.txt` is the upstream GPL text
  included with standalone app resources as well as the corresponding source.

- `GODOT-LICENSE.txt` is the engine's unmodified MIT license and copyright notice.
- `GODOT-COPYRIGHT.txt` is the upstream copyright and license inventory for Godot
  and its bundled third-party components.

Both files are copied beside Windows/Android build outputs and included in game
resources. Keep the notices when redistributing builds.

The source ZIP also includes `simulation` build inputs and lockfile, the native C
bridge, exact upstream source, and tools needed to reproduce each release.
Downloaded toolchains and `node_modules` are excluded; build scripts fetch pinned
official tools locally. There are no official Umamusume character/game assets. Imported VRM models
stay on the user's device and keep their own licences.

Original sources:

- https://github.com/godotengine/godot/blob/4.5.2-stable/LICENSE.txt
- https://github.com/godotengine/godot/blob/4.5.2-stable/COPYRIGHT.txt
