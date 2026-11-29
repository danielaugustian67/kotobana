# Dictionary data

Builds `assets/db/dictionary.db.gz` (+ `manifest.json`), the offline Japanese–English dictionary in the Review tab.
Trimmed copy of the old app's `Previous-app/data_pipeline`: JMdict (English) + JLPT levels only.

## Rebuild

```bash
pip install -r tool/dictionary/requirements.txt
python -X utf8 tool/dictionary/build_all.py                  # downloads sources, builds, tests, exports
python -X utf8 tool/dictionary/build_all.py --skip-download  # reuse tool/dictionary/sources
```

`-X utf8` is needed on Windows (the scripts print non-ASCII). Steps: download → parse JMdict → merge JLPT levels →
derived columns → search indexes (B-tree + FTS5 trigram + FTS5 unicode61) → finalize → test & benchmark → export.

Outputs: `tool/dictionary/output/dictionary.db` (the Dart tests in `test/dictionary/` read it) and the two asset
files. The app unpacks the `.gz` once (`lib/features/dictionary/db_installer.dart`) and re-unpacks when the
manifest's sha256 changes.

The schema keeps the old Indonesian columns (`gloss_id`, `gloss_id_stem`); they are empty here.

## Sources and licences

- **JMdict** — [EDRDG](http://www.edrdg.org/), Creative Commons Attribution-ShareAlike. The app must credit it
  (the database's `meta.attribution` holds the text).
- **JLPT levels** — [yomitan-jlpt-vocab](https://github.com/stephenmk/yomitan-jlpt-vocab) (Jonathan Waller's lists).
