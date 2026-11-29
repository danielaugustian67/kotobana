# Lesson Vocabulary: design

## Intent

Di Home sudah ada baris **Vocabulary**, tapi isinya masih "Coming soon". Baris itu harus membuka lesson kosakata
yang benar-benar bisa dipelajari. Jalur pulau di tab Learn nanti menjadi gabungan semua lesson.
Karena itu, Vocabulary mendapat halaman sendiri dengan tampilan yang berbeda. Lesson-nya disusun
supaya nanti bisa ikut ditampilkan di jalur pulau.

## Goals

- Halaman Vocabulary: daftar lesson per level N5 → N1, dengan progres "x / y words learned".
- Lesson: kartu kata satu per satu (kata, cara baca, arti bahasa Inggris, level, tombol 🔊), lalu **kuis**,
  lalu halaman "Lesson complete" dengan skornya.
- Progres di-sync ke backend kalau user sudah login.
- Semua lesson langsung terbuka (keputusan user). Lesson pertama yang belum selesai ditandai *continue*.
- Baris Vocabulary di Home menampilkan progres N5 yang asli, bukan angka 120/700 hasil hard-code.

## Non-goals

- Review berkala (SRS). Bisa ditambahkan nanti di atas kuis (pilihan A dari user).
- Arti bahasa Indonesia (keputusan user).
- File audio rekaman.
- Sync progres kanji.
- Memasukkan lesson ke jalur pulau.

## Approaches

- Jalur pulau dipakai ulang atau disalin. **Ditolak**: pulau disiapkan untuk jalur gabungan semua lesson.
- **Dipilih: halaman daftar lesson sendiri** dengan gaya sakura seperti Home. Data dan layar kartu
  terpisah dari halaman daftar, jadi nanti jalur gabungan bisa memakai keduanya.

## Data

- Dibuat oleh `tool/build_vocab_asset.py` dari `dataset/JLPT_vocab_ALL.csv` dan JMdict (`JMdict_e`, EDRDG, CC BY-SA 4.0).
  Arti bahasa Inggris dipilih user.
- Pencocokan: kata yang ber-kanji dicocokkan ke entri dengan `keb == kata` dan `reb == bacaan`. Kata kana dicocokkan dengan `reb == kata`.
  Kalau ada beberapa entri yang cocok, entri yang punya tag prioritas (`ke_pri`/`re_pri`) dipakai lebih dulu.
- Arti diambil dari glosa sense pertama, paling banyak 3, digabung dengan `; `. Jumlah kata yang tidak ketemu dilaporkan.
  Kata yang tidak ketemu tetap dimasukkan dengan arti kosong. *(Keputusanku: daftar kata tetap lengkap.)*
- Output `assets/data/vocab.json`: `[[kata, bacaan, level, arti], …]`, N5 dulu, urutannya mengikuti dataset.

## Lesson

- 10 kata per lesson (seperti aplikasi lama), per level, tanpa mencampur level. N5: 700 kata → 70 lesson.
- ID lesson `vocab-n5-l1`, … Progres disimpan di secure storage dengan key-nya sendiri (seperti `KanjiProgress`), dalam bentuk JSON (lihat Sync).
- Satu kata dihitung "learned" kalau lesson-nya selesai.

## Kuis (pilihan A)

- Muncul setelah kartu terakhir. Satu soal untuk setiap kata di lesson (10 soal), dengan urutan diacak.
- Ada dua jenis soal, berselang-seling:
  - **kata → arti**: pilih dari 4 arti.
  - **🔊 → kata**: audio diputar otomatis, lalu pilih dari 4 kata.
  Kata yang artinya kosong selalu mendapat soal audio.
- Pengecoh (3 per soal) diambil acak dari kata lain di level yang sama, dan tidak boleh sama dengan jawabannya.
- Kalau jawaban salah, jawaban yang benar langsung ditandai, lalu kuis lanjut. Tidak ada syarat lulus.
- Lesson menjadi *done* setelah kuis selesai. Skor = benar / jumlah soal (0–1). Lesson boleh diulang.
  Skor terbaik dipertahankan, mengikuti aturan konflik backend (status, lalu skor).

## Audio

Memakai `flutter_tts` dengan bahasa `ja-JP`, sama seperti aplikasi lama. Teks yang dibacakan adalah cara bacanya (kana).
Kalau HP tidak punya suara Jepang, tombol 🔊 tidak melakukan apa-apa. Soal audio lalu memakai fallback:
cara baca ditampilkan sebagai teks. *(Keputusanku.)*

## Sync

- Progres lokal tetap menjadi sumber tampilan, supaya tetap jalan offline dan untuk tamu.
  Isinya: lesson ID → `{status, score, completed_at, client_updated_at}`.
- Kalau user sudah login:
  - Saat halaman Vocabulary dibuka, `GET /sync/user_lesson_progress` dipanggil (semua halaman, `since` dari pull terakhir),
    lalu digabung ke data lokal dengan aturan yang sama seperti backend.
  - Setiap lesson selesai, `POST` satu baris.
  - Push yang gagal ditandai *pending* dan dikirim lagi saat halaman dibuka berikutnya.
- `id` baris = UUIDv5 dari `lesson:<lessonId>` dengan namespace aplikasi lama `6f1c2b8e-4a7d-5c3e-9b21-0d4e8f7a6c51`
  (`Previous-app/lib/core/ids.dart`). Dengan begitu ID-nya sama di semua HP, dan `unique (user_id, lesson_id)` tidak pernah bentrok.
- Dependency baru: `uuid` dan `flutter_tts`.

## Tampilan

```
←  Vocabulary
   120 / 8505 words learned
   N5 ─────────────── 120 / 700
   [✓ Lesson 1   会う 青 赤 …   10 words · 9/10]
   [▶ Lesson 2   朝 開く …      10 words · continue]
   …
   N4 ─────────────── 0 / 649
   …
   Vocabulary data: JMdict © EDRDG, CC BY-SA 4.0
```

- Daftar dibangun secara lazy, karena totalnya sekitar 850 lesson.
- Layar lesson memakai pola `KanjiLessonScreen`: progress bar, satu kartu per halaman, tombol Next/Finish lesson/Done,
  dan `pop(true)` kalau selesai.

## Diserahkan ke builder

Nama file dan widget, detail gaya mengikuti `home_screen.dart`/`kanji_lesson_screen.dart`, dan detail tes.
