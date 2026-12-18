"""Read-only checks for shipped data, archive contents and checksums.

Godot PCK format reference: Godot4.5 core/io/file_access_pack.cpp.
Signatures/SDK/ABI/alignment are checked separately by the Android tools.
"""
from pathlib import Path
import hashlib
import json
import struct
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
VERSION = sys.argv[1] if len(sys.argv)>1 else '0.7.0'
CENSUS_VERSION = sys.argv[2] if len(sys.argv)>2 else VERSION
assert all(part.isdecimal() for part in VERSION.split('.')) and len(VERSION.split('.'))==3
sha = lambda data: hashlib.sha256(data).hexdigest()
# Expand both regional files without relying on an export-generated manifest.
paths = [f'{d}/{n}_{r}.{e}' for d,n,e in [('simulation','umalator','js'),('data','catalog','json'),
         ('data','skill-update-baseline','json')] for r in ['global','jp']]
expected = {p:sha((ROOT/p).read_bytes()) for p in paths}
paths.append('data/build-rating.json')
expected['data/build-rating.json'] = sha((ROOT/'data/build-rating.json').read_bytes())
paths.append('data/starting-stalls.json')
expected['data/starting-stalls.json'] = sha((ROOT/'data/starting-stalls.json').read_bytes())
exe = ROOT/'builds/windows/UmaRaceStudio.exe'
with exe.open('rb') as f:
    def u32(): return struct.unpack('<I',f.read(4))[0]
    def u64(): return struct.unpack('<Q',f.read(8))[0]
    total = exe.stat().st_size
    f.seek(-12,2); size=u64(); assert u32()==0x43504447
    start=total-12-size; assert start>=0
    f.seek(start); assert u32()==0x43504447 and u32()==3
    godot=[u32(),u32(),u32()]; assert u32()==2
    base=start+u64(); directory=start+u64(); assert base<directory<total-12
    f.seek(directory); count=u32(); assert 0<count<10000
    entries={}
    for _ in range(count):
        length=u32(); assert 0<length<4096
        name=f.read(length).rstrip(b'\0').decode('utf-8').removeprefix('res://')
        offset=u64(); length=u64(); md5=f.read(16); flags=u32()
        assert flags==0 and base+offset+length<=directory and name not in entries
        entries[name]=(base+offset,length,md5)
    for name,(offset,length,md5) in entries.items():
        f.seek(offset); payload=f.read(length)
        assert hashlib.md5(payload).digest()==md5, name
        if name in expected: assert sha(payload)==expected[name], name
    assert set(expected)<=set(entries)

apk=ROOT/f'builds/UmaRaceStudio-Android-v{VERSION}.apk'
native={'lib/arm64-v8a/libuma_js_runtime.android.arm64.so':'native/bin/libuma_js_runtime.android.arm64.so',
        'lib/armeabi-v7a/libuma_js_runtime.android.arm32.so':'native/bin/libuma_js_runtime.android.arm32.so'}
with zipfile.ZipFile(apk) as z:
    assert z.testzip() is None
    for p,digest in expected.items(): assert sha(z.read('assets/'+p))==digest, p
    for p,source in native.items(): assert sha(z.read(p))==sha((ROOT/source).read_bytes()), p

counts={}
for kind in ['Windows','Source']:
    archive=ROOT/f'builds/UmaRaceStudio-{kind}-v{VERSION}.zip'
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
        checked=0
        for entry in z.infolist():
            if entry.is_dir(): continue
            name=entry.filename.replace('\\','/')
            assert not name.startswith('/') and '..' not in Path(name).parts
            source=(ROOT/'builds/windows'/name) if kind=='Windows' else ROOT/name
            assert source.is_file() and sha(source.read_bytes())==sha(z.read(entry)), name
            checked+=1
        counts[kind]=checked
        if kind=='Source':
            for required in ['simulation/field_jp_data.json','tools/export-jp-field-data.py','docs/REGIONAL-TRAFFIC-AUDIT.md','LICENSE']:
                assert required in z.namelist(), required
            if VERSION in ('0.8.3','0.8.4'):
                for required in ['simulation/course_traffic_data.json','tools/export-course-traffic.py',
                                 'builds/build-reports/traffic-global-v0.8.2.json','builds/build-reports/traffic-global-v0.8.3.json']:
                    assert required in z.namelist(), required

lines=(ROOT/f'builds/SHA256SUMS-v{VERSION}.txt').read_text(encoding='utf-8-sig').splitlines()
for line in lines:
    digest,name=line.split(None,1); name=name.strip().lstrip('*')
    assert sha((ROOT/'builds'/name).read_bytes())==digest.lower(), name
for region in ['global','jp']:
    census=json.loads((ROOT/f'builds/skill-coverage/execution-{region}-v{CENSUS_VERSION}.json').read_text(encoding='utf-8'))
    assert census['counts']['failed']==0 and census['counts']['completed']==census['counts']['available']
    assert census['bundle_sha256']==expected[f'simulation/umalator_{region}.js']
report={'version':VERSION,'windows_embedded_files':count,'source_data_hashes':len(expected),'android_native_hashes':len(native),
        'archives':counts,'checksum_entries':len(lines),'census_bundles_match':True,'census_version':CENSUS_VERSION,'result':'pass'}
(ROOT/f'builds/build-reports/payload-verification-v{VERSION}.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
print(json.dumps(report,indent=2))
