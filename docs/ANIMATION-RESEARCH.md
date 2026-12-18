# Animation research and presentation design

Reviewed 25 October 2026 for v0.3.0. These are production references and original implementation choices, not access to Cygames' proprietary animation code or assets.

## What the public sources establish

- **Cygames' motion-capture workflow.** The studio describes capturing performances, previewing them on character models in real time, and reviewing the result with the project team. Its concrete Umamusume examples are winning concerts and PakaTube. This supports reviewing motion on the final character, but does not establish how every race-running clip is authored. [Motion Made Magic, Cygames Magazine](https://magazine.cygames.co.jp/en/archives/1037631925/).
- **Character and motion design.** Cygames' own 2021 conference includes sessions on Umamusume character construction and motion design. The conversation-animation abstract specifically discusses sharing motion across different heights/body shapes and making transitions convey the intended performance. The published abstracts do not disclose a complete race-animation state machine. [Cygames Tech Conference 2021](https://techcon.cygames.jp/2021/).
- **Speed and stride should agree.** Epic's pose-warping documentation explains changing stride length and foot positions to match movement speed. This is a general game-animation technique, not evidence that Umamusume uses Unreal or that exact implementation. [Epic Games: Pose Warping](https://dev.epicgames.com/documentation/unreal-engine/pose-warping-in-unreal-engine).
- **Animation and movement can be separated.** Godot documents animation blending, states, and root motion. Here, movement belongs to the precomputed race trace, so the animation must follow it rather than use root motion to drive the race result. [Godot 4.5: Using AnimationTree](https://docs.godotengine.org/en/4.5/tutorials/animation/animation_tree.html).

## Review of the earlier presentation

The previous runner used almost sinusoidal thigh swings with a simple knee bend. It lacked clear foot-contact and recovery phases, and the torso/hips moved as one unit. Multiplying all elapsed time by the current speed could abruptly change the pose when speed changed. Hair and ears were static, while very large floating numbers competed with the character silhouette.

The neon lane bands and high broadcast viewpoint made the venue look like a small athletics oval. The chase camera could place feet behind the phone layout's controls. The application also advanced replay poses through a 30 Hz controller gate even though the trace reader supports interpolation at arbitrary times.

## Original implementation

The update uses a hierarchy of articulated original meshes and procedural poses. It does not contain motion-capture recordings, extracted Umamusume models, or Cygames animation clips.

- Separate contact, toe-off, recovery and reach phases give the legs a readable run cycle, with coordinated opposite arm motion.
- Hips and shoulders counterrotate; head stabilization and delayed hair, ear and tail motion make the body less rigid.
- The visual posture responds to speed, energy and race progress. A final-section effort pose is illustrative: the replay does not expose an authoritative per-frame final-spurt flag.
- Distance/time from the trace determines the pose. A paused trace freezes the character; replaying or seeking to the same state reproduces its pose.
- Camera framing accounts for the visible controls. The broadcast, chase and overview views remain selectable.
- Continuous turf, restrained mowing variation, slimmer rail details and a more muted stadium palette improve the venue's visual hierarchy.
- The controller samples the precomputed 15 Hz trace each render frame. This removes the separate 30 Hz display gate without changing the solver step or recorded finish times.

This is a lightweight procedural approximation suitable for the current two-build comparison app. It is not equivalent to a production skinned character with an authored motion library, full cloth/hair physics, facial blend shapes or perfect world-space foot locking. The compressed illustrative oval also differs from the calculation course's true geometry.

## Review and reproducibility

`tools/capture-review.gd` records actual app screens with labelled example builds. `tools/capture-motion.gd` records consecutive rendered frames from the same application and trace; the companion PowerShell tool encodes them as a GIF without synthesizing intermediate frames. The loop has an intentional end-to-start cut.

Use the motion previews to inspect knee recovery, arm opposition, torso stability and secondary motion. Static screenshots cannot establish animation quality by themselves. Physical Android performance still needs on-device review.

## v0.9 visual redesign

Reviewed 18 December 2026. This redesign replaces the primitive-shape runners and the muted venue, which looked flat and unfinished next to the game the app models. The characters are still original and procedural: no model, texture, character design, clip or asset comes from Umamusume or Cygames.

### What the public sources establish

- **How Cygames builds its 3D characters** (Game Watch report on Cygames' Umamusume 3D model talk, <https://game.watch.impress.co.jp/docs/kikaku/1366154.html>):
  - Shadow colour is a separately painted colour, not the base colour darkened.
  - Rim light is applied to almost every character.
  - Outlines are an inverted hull pushed out along smoothed normals.
  - Eye highlights are a separate layer over the eye.
- **Body proportions** are shared by all characters and uniformly scaled to each character's height (<https://game.watch.impress.co.jp/docs/kikaku/1366170.html>).
- **Renderer features.** Godot 4.5 Compatibility supports glow (added in 4.3), depth fog, tonemapping and colour adjustments. It does not support depth of field, SSAO or SSR (<https://docs.godotengine.org/en/4.5/tutorials/rendering/renderers.html>).
- **JRA furlong poles** mark the remaining distance every 200 m (<https://www.jra.go.jp/kouza/yougo/ha_list.html>).

Values such as band softness, outline width, lean angles and colour choices are our own design choices, informed by race footage. They are not measured from the game.

### Implementation

- **Geometry and materials.** `runner_visual.gd` generates tapered swept tubes and ellipsoids with analytic normals and per-vertex colours. The vertex alpha selects the shading kind: cloth, skin, face, hair or metal. One shared toon material, with an outline pass, serves every runner, so each body segment is a single draw call (plus its outline).
- **Toon shading.**
  - Two lighting bands, with tinted shadows: violet on cloth, warm pink on skin.
  - Faces use a softer terminator so the nose and cheeks never get harsh shadows.
  - A view-dependent rim light.
  - A head-height "angel ring" highlight on hair.
  - A toon specular highlight on shoe plates.
- **Outlines.** An inverted hull whose width is limited in screen pixels (scaled to the viewport height). Distant runners therefore keep thin lines instead of turning into dark blobs, and the line colour follows the underlying colour.
- **Faces.** A decal shader draws the features on small grids projected onto the head:
  - eyes: lash line, a gradient iris with a darker rim and pupil, two highlights and a lower reflection;
  - brows, mouth and blush.
  Blinking scales the eye pivots, as before.
- **Character variety.** Each runner's ID deterministically selects:
  - a hairstyle (high ponytail, twin tails, bob, long straight, side braid);
  - eye and skin tone;
  - a white forelock "blaze";
  - an ear cover;
  - a racing-silk jersey pattern.
  The roster colour and hair colour still come from the build.
- **Motion.** The same distance-driven gait drives the runner, so pausing, seeking and replaying still reproduce the exact pose, and the 30/60 fps equivalence still holds. Changes from before:
  - forward lean grows with effort;
  - a fuller arm pump;
  - the head stays level;
  - ears pin back with effort;
  - hair and tail stream back with speed.
  - Effects such as the aura animate from replay time, not shader `TIME`, so they freeze when the replay is paused.
- **Venue.**
  - Sky shader with flat cel clouds.
  - Track shader with mowing stripes along the course, worn inside lanes and harrowed dirt.
  - Cel (toon) diffuse on stadium materials.
  - Depth fog only beyond 260 m, so the overview stays clear.
  - The static stadium is still merged into fewer than 60 batches for mobile.

### Limits

These are still procedural shapes, not hand-sculpted, skinned models. There is no cloth or hair physics, no facial expression set and no motion-capture library. On weak Android GPUs the outline pass roughly doubles the runner draw calls; it is the first thing to disable if a device struggles.
