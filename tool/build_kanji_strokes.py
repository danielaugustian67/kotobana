"""Builds assets/data/kanji_strokes.json from the KanjiVG zip in dataset/: stroke paths for every kanji in kanji.json.

Run from the repo root: python -I tool/build_kanji_strokes.py
Output: {"kanji": ["svg path d of stroke 1", ...]} in KanjiVG's 109x109 box, strokes in writing order.
KanjiVG (c) Ulrich Apel, CC BY-SA 3.0 (http://kanjivg.tagaini.net); this file is shared under the same licence.
"""
import json
import pathlib
import re
import zipfile

root = pathlib.Path(__file__).resolve().parent.parent
kanji = [row[0] for row in json.loads((root / 'assets/data/kanji.json').read_text(encoding='utf-8'))]
zf = zipfile.ZipFile(root / 'dataset/kanjivg-20260714-all.zip')
stroke = re.compile(r'<path id="kvg:[0-9a-f]+-s(\d+)"[^>]*?\sd="([^"]+)"')

out, missing = {}, []
for k in kanji:
    name = f'kanji/{ord(k):05x}.svg'
    if name not in zf.NameToInfo:
        missing.append(k)
        continue
    found = sorted((int(n), d) for n, d in stroke.findall(zf.read(name).decode('utf-8')))
    assert [n for n, _ in found] == list(range(1, len(found) + 1)), f'stroke numbers of {k}'
    out[k] = [d for _, d in found]

dest = root / 'assets/data/kanji_strokes.json'
dest.write_text(json.dumps(out, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
print(f'{len(out)} kanji, missing {len(missing)}: {"".join(missing)} -> {dest} ({dest.stat().st_size // 1024} KB)')
