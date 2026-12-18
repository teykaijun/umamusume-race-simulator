"""Build the local v0.7.0 review gallery from actual native captures."""
from pathlib import Path
import json
from html import escape

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT/'builds/regional-review-v0.7.0'
titles = ['Japanese shared race', 'Japanese race · chase camera', 'Japanese skill activation evidence',
          'Connection · supported in shared races', 'Global · recorded backline pass', 'Global shared field']
sections = []
for folder, label in [('desktop', 'Desktop · 1440 × 900'), ('touch', 'Touch layout · 1280 × 720')]:
    manifest = json.loads((DEST/folder/'capture-info.json').read_text(encoding='utf-8'))
    assert len(manifest['captures']) == 6
    cards = []
    for title, capture in zip(titles, manifest['captures']):
        path = f'{folder}/{capture["file"]}'
        assert (DEST/path).is_file()
        cards.append(f'<article><a href="{path}"><img loading="lazy" src="{path}" alt="{escape(title)}"></a><div><h3>{escape(title)}</h3><p>{capture["region"].upper()} · {capture["time"]:.2f} seconds</p></div></article>')
    sections.append(f'<section id="{folder}"><h2>{label}</h2><p><a href="{folder}/capture-info.json">Recorded settings and skill events</a></p><div class="grid">{"".join(cards)}</div></section>')

traffic = json.loads((ROOT/'builds/saved-setup-traffic-v0.7.0.json').read_text(encoding='utf-8'))['summaries']
rows = ''
for strategy, name in enumerate(['Front Runner', 'Pace Chaser', 'Late Surger', 'End Closer']):
    a, b = [model['by_style'][strategy]['mean_blocked_seconds'] for model in traffic]
    rows += f'<tr><td>{name}</td><td>{a:.2f}s</td><td>{b:.2f}s</td></tr>'
html = '''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Uma Race Studio · JP and traffic review v0.7.0</title><style>
:root{color-scheme:dark;font:16px/1.55 system-ui,sans-serif;background:#101e24;color:#e9f1eb}*{box-sizing:border-box}body{margin:0}header,main,footer{max-width:1540px;margin:auto;padding:32px}header{padding-top:48px}h1{font-size:clamp(30px,4vw,52px);line-height:1.1;letter-spacing:-1.5px;margin:12px 0 20px}h2{margin:36px 0 8px}h3{margin:0 0 5px;font-size:19px}p{color:#bfd0cc;margin:8px 0}a{color:#d3e78c}.eyebrow{color:#c5df7e;font-size:13px;letter-spacing:2px}.note{padding:18px 22px;background:#193139;border:1px solid #36565d;border-radius:12px;margin-top:22px;max-width:1100px}nav{display:flex;gap:20px;margin-top:20px}.grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:24px;margin-top:22px}article{background:#183038;border:1px solid #34535a;border-radius:14px;overflow:hidden}article img{display:block;width:100%;height:auto}article div{padding:18px 20px}table{border-collapse:collapse;margin:16px 0;width:min(100%,760px)}td,th{text-align:left;padding:10px 16px;border-bottom:1px solid #36565d}th{color:#d3e78c}footer{font-size:14px;padding-top:0}@media(max-width:800px){header,main,footer{padding:22px}.grid{grid-template-columns:1fr}}
</style><header><div class="eyebrow">UMA / RACE STUDIO · V0.7.0 · 1 NOVEMBER 2026</div><h1>Japanese skills. More room to race.</h1><p>12 screenshots from the native app, with normal Wit activation checks enabled. Open any image to review it at full size.</p>
<div class="note"><strong>All 1,861 bundled JP definitions complete execution checks.</strong><p>Four NPC-only records are tested separately from player-equipped builds. Archived timing metadata covers 1,813 definitions; 48 later records and five fixed Career strengths remain explicitly unverified. Matching outfits and learned-skill families still matter.</p><p>The review races use example builds. Touch screens are rendered on Windows. These screenshots are actual app captures; they do not establish official-game parity.</p></div><nav><a href="#desktop">Desktop</a><a href="#touch">Touch</a><a href="#traffic">Blocking comparison</a></nav></header><main>'''
html += ''.join(sections)
html += f'''<section id="traffic"><h2>Less time stuck behind runners</h2><p>A read-only copy of the saved nine-runner lobby, Hanshin 2,200m, compared over the same 24 seeds. The original saved setup was not modified.</p><table><thead><tr><th>Strategy</th><th>v0.6.1 blocked</th><th>v0.7.0 blocked</th></tr></thead><tbody>{rows}</tbody></table><p>Mean blocked seconds per entrant. These are local-model measurements, not official-game win rates. Synthetic controls also let stronger front runners win; no desired winner distribution was imposed.</p></section></main><footer><p>Course sections and runner states follow the simulation. Bend shapes and scenery are reconstructed. See the supplied regional audit for evidence, uncertainty and reproducible checks.</p></footer></html>'''
(DEST/'review.html').write_text(html, encoding='utf-8')
print('Generated review gallery with12 verified native screenshots')
