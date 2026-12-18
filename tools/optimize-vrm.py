#!/usr/bin/env python3
"""Shrink the textures inside a .vrm (binary glTF) so it suits a phone.

Usage: python3 tools/optimize-vrm.py INPUT.vrm OUTPUT.vrm [--max 1024] [--normal-max 512] [--thumb-max 256]

Only embedded PNG/JPEG images are resized. Meshes, bones, materials and the
VRM metadata (including its licence fields) are copied unchanged.
Requires Pillow.
"""
import argparse
import io
import json
import struct
import sys

from PIL import Image

GLB_MAGIC = 0x46546C67
JSON_CHUNK = 0x4E4F534A
BIN_CHUNK = 0x004E4942


def read_glb(data):
    magic, version, length = struct.unpack_from('<III', data, 0)
    if magic != GLB_MAGIC or version != 2 or length != len(data):
        raise ValueError('not a glTF 2.0 binary file')
    offset = 12
    chunks = {}
    while offset < length:
        size, kind = struct.unpack_from('<II', data, offset)
        chunks[kind] = data[offset + 8:offset + 8 + size]
        offset += 8 + size
    return json.loads(chunks[JSON_CHUNK]), chunks.get(BIN_CHUNK, b'')


def pad(blob, fill):
    return blob + fill * ((4 - len(blob) % 4) % 4)


def thumbnail_index(document):
    vrm0 = document.get('extensions', {}).get('VRM', {}).get('meta', {})
    if 'texture' in vrm0:
        return document['textures'][vrm0['texture']].get('source', -1)
    vrm1 = document.get('extensions', {}).get('VRMC_vrm', {}).get('meta', {})
    return vrm1.get('thumbnailImage', -1)


def normal_images(document):
    found = set()
    for material in document.get('materials', []):
        info = material.get('normalTexture')
        if info is not None:
            found.add(document['textures'][info['index']].get('source', -1))
    for prop in document.get('extensions', {}).get('VRM', {}).get('materialProperties', []):
        index = prop.get('textureProperties', {}).get('_BumpMap')
        if index is not None:
            found.add(document['textures'][index].get('source', -1))
    return found


def resize(blob, mime, limit):
    image = Image.open(io.BytesIO(blob))
    if max(image.size) <= limit:
        return blob
    scale = limit / max(image.size)
    size = (max(1, round(image.size[0] * scale)), max(1, round(image.size[1] * scale)))
    image = image.resize(size, Image.LANCZOS)
    out = io.BytesIO()
    if mime == 'image/jpeg':
        image.convert('RGB').save(out, 'JPEG', quality=90)
    else:
        image.save(out, 'PNG', optimize=True)
    return out.getvalue() if len(out.getvalue()) < len(blob) else blob


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('input')
    parser.add_argument('output')
    parser.add_argument('--max', type=int, default=1024)
    parser.add_argument('--normal-max', type=int, default=512)
    parser.add_argument('--thumb-max', type=int, default=256)
    args = parser.parse_args()
    document, binary = read_glb(open(args.input, 'rb').read())
    if len(document.get('buffers', [])) != 1 or 'uri' in document['buffers'][0]:
        raise SystemExit('only single-buffer binary VRM files are supported')
    views = document['bufferViews']
    replacements = {}
    thumb = thumbnail_index(document)
    normals = normal_images(document)
    for index, image in enumerate(document.get('images', [])):
        mime = image.get('mimeType', 'image/png')
        if 'bufferView' not in image or mime not in ('image/png', 'image/jpeg'):
            continue  # WebP, KTX2 and external images are left as they are
        view = views[image['bufferView']]
        start = view.get('byteOffset', 0)
        blob = binary[start:start + view['byteLength']]
        limit = args.thumb_max if index == thumb else args.normal_max if index in normals else args.max
        replacements[image['bufferView']] = resize(blob, mime, limit)
    rebuilt = bytearray()
    for index, view in enumerate(views):
        start = view.get('byteOffset', 0)
        blob = replacements.get(index, binary[start:start + view['byteLength']])
        while len(rebuilt) % 4:
            rebuilt.append(0)
        view['byteOffset'] = len(rebuilt)
        view['byteLength'] = len(blob)
        view['buffer'] = 0
        rebuilt.extend(blob)
    document['buffers'] = [{'byteLength': len(rebuilt)}]
    json_blob = pad(json.dumps(document, ensure_ascii=False, separators=(',', ':')).encode('utf-8'), b' ')
    bin_blob = pad(bytes(rebuilt), b'\0')
    total = 12 + 8 + len(json_blob) + 8 + len(bin_blob)
    with open(args.output, 'wb') as handle:
        handle.write(struct.pack('<III', GLB_MAGIC, 2, total))
        handle.write(struct.pack('<II', len(json_blob), JSON_CHUNK) + json_blob)
        handle.write(struct.pack('<II', len(bin_blob), BIN_CHUNK) + bin_blob)
    print(f'{args.input}: {len(binary)} -> {len(bin_blob)} bytes of binary data')


if __name__ == '__main__':
    sys.exit(main())
