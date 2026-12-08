"""Rows of dataset/JLPT_vocab_ALL.csv that the PDF-to-CSV conversion broke, keyed by (word, reading, level) as they
appear there. Used by build_vocab_asset.py, and once by `python -I tool/vocab_fixes.py` to patch
assets/data/vocab.json in place (that needs no JMdict download).

None drops the row: a word/reading pair swapped with its neighbour's (いい/よい next to いい/いい and よい/よい), a
fragment of a split line, or an OCR'd single kanji with no meaning. Otherwise (word, reading, meaning) replaces it:
a part-of-speech note read as the reading ("うん", "（感）"), or a word cut at the line end ("オートメーショ").
"""
import json
import pathlib

BROKEN = {
    # N5: swapped pairs; each word is also listed with its own reading.
    ('いい', 'よい', 5): None,
    ('よい', 'いい', 5): None,
    ('じゃあ', 'じゃ', 5): None,
    ('より', 'ほう', 5): None,
    ('ほう', 'より', 5): None,
    # N3: part-of-speech notes read as readings.
    ('うん', '（感）', 3): ('うん', 'うん', 'yeah; uh-huh; OK'),
    ('しまい', '（終わり）', 3): ('しまい', 'しまい', 'end; close; finish'),
    ('しまう', '（終わる）', 3): ('しまう', 'しまう', 'to finish; to put away; to end up doing'),
    ('しまった', '（感）', 3): ('しまった', 'しまった', 'oops!; damn it!'),
    ('すみませ', '（感）', 3): ('すみません', 'すみません', "excuse me; I'm sorry; thank you"),
    ('それ', '（接。感）', 3): ('それ', 'それ', 'that (one); well then; there!'),
    ('できる', '（可能。出現。', 3): ('できる', 'できる', 'to be able to; to come into being; to be made'),
    ('発生）', '発生）', 3): None,
    ('どう', '（接。副）', 3): ('どう', 'どう', 'how; in what way'),
    ('とん', '（1000', 3): ('トン', 'トン', 'ton (1000 kg)'),
    ('ね', '（感）', 3): ('ね', 'ね', "right?; isn't it?; hey"),
    ('ノー', '（no）', 3): ('ノー', 'ノー', 'no'),
    ('はあ', '（感）', 3): ('はあ', 'はあ', 'yes; I see; huh?'),
    ('はい', '（感）', 3): ('はい', 'はい', 'yes; OK; here (present)'),
    ('ふと', '（副）', 3): ('ふと', 'ふと', 'suddenly; by chance; unexpectedly'),
    ('よろしく', '（感）', 3): ('よろしく', 'よろしく', 'please treat me well; best regards'),
    # N2: cut words, notes as readings, and fragments.
    ('アイデア', 'アイ', 2): None,
    ('あひら', 'あひら', 2): None,
    ('いっていらっし', 'いっていらっし', 2): ('いっていらっしゃい', 'いっていらっしゃい', 'see you later; take care (to someone leaving)'),
    ('ゃい', 'ゃい', 2): None,
    ('いってらっしゃ', 'いってらっしゃ', 2): ('いってらっしゃい', 'いってらっしゃい', 'see you later; take care (to someone leaving)'),
    ('いってまいりま', 'いってまいりま', 2): ('いってまいります', 'いってまいります', "I'm off; I'll be back (when leaving)"),
    ('オートメーショ', 'オートメーショ', 2): ('オートメーション', 'オートメーション', 'automation'),
    ('おげんきで', 'おげんきで', 2): ('おげんきで', 'おげんきで', 'take care; stay well'),
    ('おまたせしまし', 'おまたせしまし', 2): ('おまたせしました', 'おまたせしました', 'sorry to have kept you waiting'),
    ('おまちください', 'おまちください', 2): ('おまちください', 'おまちください', 'please wait'),
    ('かしこまりまし', 'かしこまりまし', 2): ('かしこまりました', 'かしこまりました', 'certainly; understood (polite)'),
    ('ごぞんじですか', 'ごぞんじですか', 2): ('ごぞんじですか', 'ごぞんじですか', 'do you know? (honorific)'),
    ('しいんと', '（する）', 2): ('しいんと', 'しいんと', 'silent; hushed'),
    ('じゅうたん', '（カーペット）', 2): ('じゅうたん', 'じゅうたん', 'carpet; rug'),
    ('だいいち', '（副）', 2): ('だいいち', 'だいいち', 'first of all; to begin with'),
    ('×', 'ばつ', 2): ('×', 'ばつ', 'x mark (wrong); cross'),
    ('ぺん', 'ぺん', 2): None,
    ('ミリ', '（メートル）', 2): ('ミリ', 'ミリ', 'millimetre; milli-'),
    ('やたらに', 'やたらに', 2): ('やたらに', 'やたらに', 'recklessly; indiscriminately; excessively'),
    ('レクリェーショ', 'レクリェーショ', 2): ('レクリエーション', 'レクリエーション', 'recreation'),
    # N1: single kanji OCR'd from the list with readings that are not words.
    ('依', 'い', 1): None,
    ('伊井', 'いい', 1): None,
    ('僅', 'きん', 1): None,
    ('巨', 'こ', 1): None,
    ('佐', 'さ', 1): None,
    ('働', 'どう', 1): None,
    ('伐', 'ばつ', 1): None,
    ('倣', 'ほう', 1): None,
    ('藍褸', 'ぼろ', 1): ('襤褸', 'ぼろ', 'rags; tattered clothes'),
    ('矢鱈に', 'やたらに', 1): ('矢鱈に', 'やたらに', 'recklessly; indiscriminately; excessively'),
}


def fixed(word, reading, level):
    """The row for this CSV entry: [word, reading, level, meaning], None to drop it, or False when it is not broken."""
    key = (word, reading, level)
    if key not in BROKEN:
        return False
    fix = BROKEN[key]
    return None if fix is None else [fix[0], fix[1], level, fix[2]]


if __name__ == '__main__':
    path = pathlib.Path(__file__).resolve().parent.parent / 'assets/data/vocab.json'
    rows = json.loads(path.read_text(encoding='utf-8'))
    out = []
    for w, r, lvl, m in rows:
        f = fixed(w, r, lvl)
        if f is False:
            out.append([w, r, lvl, m])
        elif f is not None:
            out.append(f)
    path.write_text(json.dumps(out, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    print(f'{len(rows)} -> {len(out)} words, {sum(1 for r in out if not r[3])} without meaning -> {path}')
