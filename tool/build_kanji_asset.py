"""Builds assets/data/kanji.json from dataset/: every JLPT kanji, N5 first, with up to 3 example words and its
on'yomi (katakana) and kun'yomi (hiragana, `.` before okurigana) from KANJIDIC2 (edrdg.org, CC BY-SA 4.0).

Run from the repo root: python -I tool/build_kanji_asset.py
Output rows: [kanji, jlpt_level, [[word, reading], ...], [on, ...], [kun, ...]], kanji in dataset (frequency) order
within a level.
"""
import csv
import gzip
import json
import pathlib
import xml.etree.ElementTree as ET

root = pathlib.Path(__file__).resolve().parent.parent
kanji = json.loads((root / 'dataset/JLPT_kanji_ALL.json').read_text(encoding='utf-8'))
with open(root / 'dataset/JLPT_vocab_ALL.csv', encoding='utf-8') as f:
    vocab = [(r['Kanji'], r['Reading'], int(r['Level'])) for r in csv.DictReader(f)]

readings = {}  # kanji -> ([on], [kun]), in KANJIDIC2 order
with gzip.open(root / 'dataset/kanjidic2.xml.gz') as f:
    for c in ET.parse(f).getroot().iter('character'):
        rs = c.findall('reading_meaning/rmgroup/reading')
        readings[c.findtext('literal')] = tuple([r.text for r in rs if r.get('r_type') == t] for t in ('ja_on', 'ja_kun'))


def examples(k):
    words = {(w, r, lvl) for w, r, lvl in vocab if k in w and w != r}
    # Easiest level first, then the kanji on its own, then the shortest word.
    ranked = sorted(words, key=lambda x: (-x[2], x[0] != k, len(x[0]), x[1], x[0]))
    seen, out = set(), []
    for w, r, _ in ranked:
        if w not in seen:
            seen.add(w)
            out.append([w, r])
        if len(out) == 3:
            break
    return out


rows = [[k, lvl, examples(k), *readings.get(k, ([], []))] for lvl in (5, 4, 3, 2, 1) for k, v in kanji.items() if v == lvl]
assert len(rows) == len(kanji) and rows[0][1] == 5, 'every kanji once, N5 first'
out = root / 'assets/data/kanji.json'
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(rows, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
print(f'{len(rows)} kanji, {sum(1 for r in rows if not r[2])} without examples, '
      f'{sum(1 for r in rows if not r[3] and not r[4])} without readings -> {out}')
