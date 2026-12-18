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
