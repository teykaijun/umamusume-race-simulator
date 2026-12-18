# Bundled VRM model

`sample_runner.vrm` is the VRoid sample avatar "Sendagaya Shino", released by
pixiv Inc. / VRoid Project under **CC0 1.0** (public domain dedication). Its
embedded VRM metadata says `licenseName: CC0`, `allowedUserName: Everyone`,
`commercialUssageName: Allow`; that metadata is kept unchanged.

- Source: https://raw.githubusercontent.com/madjin/vrm-samples/e16eb18/vroid/beta/Sendagaya_Shino.vrm
- Original SHA-256: `1e177c1a7b14f783a9c48395831db8616260d3bddd4154cb2784b779adca49b5`
- Bundled SHA-256: `6124f7ab7b96ba47905515cf796a1962e340ae84f7d94e47bfafc983afd9a45a`

The bundled copy was produced with
`python3 tools/optimize-vrm.py Sendagaya_Shino.vrm sample_runner.vrm`, which
only resizes embedded textures (colour 1024 px, normal maps 512 px, thumbnail
256 px) so the model suits phones. Meshes, bones and materials are unchanged.

Courtesy credit: model by pixiv Inc. / VRoid Project, CC0 1.0. This project is
not affiliated with or endorsed by pixiv or VRoid.
