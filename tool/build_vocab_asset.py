"""Builds assets/data/vocab.json from dataset/JLPT_vocab_ALL.csv plus English meanings from JMdict.

Run from the repo root: python -I tool/build_vocab_asset.py
Downloads dataset/JMdict_e.gz (EDRDG, CC BY-SA 4.0) on first run.
Output rows: [word, reading, jlpt_level, meaning], N5 first, dataset order within a level.
meaning = up to 3 glosses of the first sense that fits the writing and reading, joined with "; ";
"" when JMdict has no match.
Kanji words match on their writing, kana words on their reading (kana-only or usually-kana entries first).
"""
import csv
import gzip
import json
import pathlib
import urllib.request
from xml.etree.ElementTree import iterparse

root = pathlib.Path(__file__).resolve().parent.parent
jmdict = root / 'dataset/JMdict_e.gz'
if not jmdict.exists():
    urllib.request.urlretrieve('http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz', jmdict)

def strength(tags):
    """Sort key, most common first: more priority tags, then a lower nf (frequency band) number."""
    nf = [int(t[2:]) for t in tags if t.startswith('nf')]
    return (-len(tags), min(nf, default=99))


# Every entry as (kebs, rebs, senses, restr). kebs/rebs map each form to its priority tags; restr maps a reading to
# the writings it belongs to (empty: all, '-': none). A sense is (meaning, stagk, stagr, usually_kana, s_inf).
entries = []
with gzip.open(jmdict) as f:
    for _, el in iterparse(f):
        if el.tag != 'entry':
            continue
        senses = []
        for s in el.findall('sense'):
            glosses = [g.text for g in s.findall('gloss') if g.text][:3]
            if glosses:
                senses.append(('; '.join(glosses), {x.text for x in s.findall('stagk')},
                               {x.text for x in s.findall('stagr')},
                               any('usually written using kana' in (m.text or '') for m in s.findall('misc')),
                               ' '.join(i.text or '' for i in s.findall('s_inf'))))
        rebs = el.findall('r_ele')
        entries.append((
            {k.findtext('keb'): [p.text for p in k.findall('ke_pri')] for k in el.findall('k_ele')},
            {r.findtext('reb'): [p.text for p in r.findall('re_pri')] for r in rebs},
            senses,
            {r.findtext('reb'): {'-'} if r.find('re_nokanji') is not None else {x.text for x in r.findall('re_restr')}
             for r in rebs},
        ))
        el.clear()

by_keb, by_reb = {}, {}
for e in entries:
    if e[2]:
        for k in e[0]:
            by_keb.setdefault(k, []).append(e)
        for r in e[1]:
            by_reb.setdefault(r, []).append(e)

with open(root / 'dataset/JLPT_vocab_ALL.csv', encoding='utf-8') as f:
    vocab = [(r['Kanji'], r['Reading'], int(r['Level'])) for r in csv.DictReader(f)]


def sense(e, keb, reb):
    """The first sense of e that applies to this writing and reading (stagk/stagr). When some sense is noted
    "esp. <this writing>", senses noted "esp." only for other writings are skipped: 明ける "to dawn", not 空ける's
    "to empty"; 早い "early", not 速い's "fast"."""
    ok = [s for s in e[2] if (keb is None or not s[1] or keb in s[1]) and (reb is None or not s[2] or reb in s[2])]
    if keb and any(f'esp. {keb}' in s[4] for s in ok):
        ok = [s for s in ok if f'esp. {keb}' in s[4] or not any(f'esp. {k}' in s[4] for k in e[0])]
    return (ok or e[2])[0]


def has_reading(e, word, reading):
    return reading in e[1] and (not e[3][reading] or word in e[3][reading])


def meaning(word, reading):
    first = reading.split()[0] if reading else reading
    found = ''
    if word != reading:
        # Kanji word: its writing must match; prefer the entry that also has its reading (for that writing). A
        # reading-only match is used only when it is unambiguous; picking among homophones gave 灰/あく -> "evil".
        cands = by_keb.get(word, [])
        if cands:
            e = min(cands, key=lambda e: (not has_reading(e, word, first), strength(e[0][word])))
            found = sense(e, word, first if has_reading(e, word, first) else None)[0]
        elif len(by_reb.get(first, [])) == 1:
            found = sense(by_reb[first][0], None, first)[0]
    else:
        # Kana word: common kana-only or usually-kana entries (此の for この, not rare 槻 for つき) first, then the
        # most common use of this reading (本当 over 本島 for ほんとう), then JMdict order.
        cands = by_reb.get(word, [])
        if cands:
            e = min(cands, key=lambda e: (not ((not e[0] or sense(e, None, word)[3]) and e[1][word]),
                                          strength(e[1][word])))
            found = sense(e, None, word)[0]
    for tail in ('する', 'と'):  # 勉強/べんきょうする, ゆっくりと: JMdict lists the stem
        if not found and first.endswith(tail):
            found = meaning(word.removesuffix(tail), first.removesuffix(tail))
    return found


# The picked sense is wrong (or missing) for these words: (word, reading, level) -> (word, meaning).
FIXES = {
    ('見る 観る', 'みる', 5): ('見る', 'to see; to look; to watch'),
    ('なる', 'なる', 5): ('なる', 'to become'),
    ('はく', 'はく', 5): ('はく', 'to put on (shoes, trousers)'),
    ('あまり', 'あまり', 5): ('あまり', 'not very (with a negative)'),
    ('差す', 'さす', 5): ('差す', 'to put up (an umbrella)'),
    ('はし', 'はし', 5): ('はし', 'chopsticks'),
    # Ties broken by JMdict order: the auxiliary そう, 突き "thrust", 唖 "muteness", 五日 "5th day of the month".
    ('そう', 'そう', 4): ('そう', 'so; in that way; thus'),
    ('そう', 'そう', 3): ('そう', 'so; in that way; thus'),
    ('つき', 'つき', 4): ('つき', 'furnished with; including'),
    ('あ', 'あ', 4): ('あ', 'ah; oh'),
    ('いつか', 'いつか', 3): ('いつか', 'sometime; someday; one day'),
    # JMdict's "esp." notes point these at a rarer sense: 係り "linking" (grammar), 因る "based on", 素 "basis",
    # 留める "to dissuade".
    ('係り', 'かかり', 1): ('係り', 'charge; duty; person in charge'),
    ('因る', 'よる', 2): ('因る', 'to be due to; to be caused by'),
    ('素', 'もと', 3): ('素', '(raw) material; ingredient; base'),
    ('留める', 'とめる', 3): ('留める', 'to fix (in place); to fasten; to pin'),
    # Kana-only rows whose homophone wins: 姉妹 "sisters", 貪 "coveting", 死因と "cause of death".
    ('しまい', 'しまい', 3): ('しまい', 'end; close; finish'),
    ('とん', 'とん', 3): ('とん', 'ton (1,000 kg)'),
    ('しいんと', 'しいんと', 2): ('しいんと', 'silent; (deathly) quiet'),
    ('ミリ', 'ミリ', 2): ('ミリ', 'millimetre; milli-'),
    ('よろしく', 'よろしく', 3): ('よろしく', 'best regards; please treat me well'),
}


def row(w, r, lvl):
    if (w, r, lvl) in FIXES:
        return [FIXES[w, r, lvl][0], r, lvl, FIXES[w, r, lvl][1]]
    return [w, r, lvl, meaning(w, r)]


rows = [row(w, r, lvl) for lvl in (5, 4, 3, 2, 1) for w, r, l in vocab if l == lvl]
assert len(rows) == len(vocab) and rows[0][2] == 5, 'every word once, N5 first'
out = root / 'assets/data/vocab.json'
out.write_text(json.dumps(rows, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
print(f'{len(rows)} words, {sum(1 for r in rows if not r[3])} without meaning -> {out}')
