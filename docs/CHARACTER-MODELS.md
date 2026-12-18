# Character models (VRoid / VRM)

Every runner can be drawn either with the built-in anime runner or with a
**VRM** character, the open avatar format that VRoid Studio exports. The look is
presentation only: it never changes stats, skills or race results.

## Choosing a look

1. Open **Builds**, select a runner and press **Look · …**.
2. Choose one of these:
   - **Built-in anime runner**: the procedural runner, with its colours and
     hairstyle generated from the runner slot.
   - **VRoid sample runner (CC0)**: the bundled sample model.
   - A model you imported earlier.
   - **Import VRM file…**: pick a `.vrm` file (VRM 0.x or 1.0, up to 96 MB).
3. The replay rebuilds straight away.

The choice is saved in the autosaved setup, in scenarios and in portable Uma
builds. **Copy build** keeps the destination runner's look, as it does for
colours. A build or scenario opened on another device keeps the model reference;
if that device has no such model, the runner uses the built-in look.

Imported models are copied into the app's private storage
(`user://models/<name>-<hash>.vrm`), so later changes to the original file do not
affect the app. Importing the same file twice reuses one copy.

## How models are animated

The app does not use the model's own animations. The built-in runner's rig still
runs the deterministic gait (stride from distance, lean, arm pump, fatigue), and
its pose is retargeted each frame onto the model's humanoid bones:

- The model is scaled so its hip-to-ankle length matches the gait, and its leg
  IK uses the model's own thigh and shin lengths, so feet plant without sliding
  or sinking.
- T-pose arms are aligned to the rig's hanging rest pose before the arm swing is
  applied.
- The pose depends only on replay time and distance. A paused replay is frozen,
  and 30 and 60 fps give the same pose (`tests/test_vrm_runner.gd`).
- Horse ears and a tail from the built-in runner follow the model's head and
  hips and take the model's hair colour, sampled from its hair texture.
- The model's own hair and skirt spring bones (VRM secondary motion) still sway.
  They are physics, so their exact motion depends on frame timing. This is the
  only non-deterministic visual element.

## Performance

Each different model is parsed once and shared by every runner that uses it.
Surfaces that share a material are merged at load (the bundled sample goes from
67 to 18 draw surfaces). A full 18-runner field of VRM characters is still much
heavier than built-in runners. On phones, use one or two different models and
keep textures at 1024 px or smaller. `tools/optimize-vrm.py` shrinks the
textures inside a `.vrm` without touching meshes, bones or licence metadata:

```bash
python3 tools/optimize-vrm.py MyCharacter.vrm MyCharacter-mobile.vrm --max 1024 --normal-max 512
```

## Licences

- Respect each model's licence. VRM files carry their licence in their metadata,
  and the picker shows the title and author. When a VRM 1.0 model's licence asks
  for credit, the app reminds you after import. Imported models stay on your
  device and are never bundled into exports.
- The bundled sample is a CC0 VRoid sample avatar by pixiv Inc. / VRoid Project
  with resized textures. Its provenance and checksums are in
  `assets/models/vrm/README.md`.
- VRM loading uses the MIT-licensed [godot-vrm](https://github.com/V-Sekai/godot-vrm)
  addon (`addons/vrm`, `addons/Godot-MToon-Shader`), vendored unmodified at commit
  `e15199f`.
- No Cygames or Umamusume models are included. Models extracted from the game are
  not permitted.

## Limits

- Facial expressions, blinking and lip movement of VRM models are not animated.
- One VRM 1.0 sample (Seed-san) logs an addon script error while building its
  expression tracks. The model still loads and runs; only its expressions are
  missing, and the app does not use them.
- Files are checked before they are decoded. A model is refused if it links
  external files, or has more than 96 images, any image larger than 4096 px on
  a side, more than 64 megapixels of textures in total, or more than 8 million
  vertex or index elements. Only PNG, JPEG and WebP textures are accepted.
- Props that are not skinned to the skeleton (for example the bottles beside
  Seed-san's head) stay where the model author placed them and do not follow
  the run.
- VRM 1.0 models that rely on node constraints (such as the VRM Consortium's
  constraint "twist" sample) import with errors and deform badly. Use a model
  without constraints, or the built-in runner.
- Models are loaded on the main thread the first time they are used, which can
  take about a second per model.
- Physical Android devices have not been tested with VRM characters.
