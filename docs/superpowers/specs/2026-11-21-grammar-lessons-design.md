# Lesson Grammar: design

## Intent

Di Home sudah ada baris **Grammar**, tapi isinya masih "Coming soon". Baris itu harus membuka lesson grammar
N5 → N1 yang benar-benar bisa dipelajari: penjelasan pola, kalimat contoh, lalu kuis.

Kanji (read & write) dan Vocabulary sedang dikerjakan atau sudah selesai, jadi Grammar harus berdiri sendiri
dan tidak mengganggu keduanya. Jalur pulau di tab Learn nanti menjadi gabungan semua lesson. Karena itu, Grammar
mendapat halaman sendiri, sama seperti Vocabulary.

## Goals

- **Halaman Grammar:** daftar lesson per level N5 → N1, dengan progres "x / y patterns learned". Semua lesson
  langsung terbuka. Lesson pertama yang belum selesai ditandai *continue*.
- **Lesson** berisi 4 pola dan berjalan dalam tiga tahap:
  1. **Kartu pola**, satu per pola: nama pola (〜てもいいです), arti singkat dalam bahasa Inggris, bentuknya
     (Verb て-form + もいいです), dan penjelasan singkat dalam bahasa Inggris. Setelah itu kalimat-kalimat
     contohnya, masing-masing dengan furigana, romaji, terjemahan bahasa Inggris, dan tombol 🔊.
  2. **Kuis.** Untuk setiap pola ada tiga soal:
     - **isi bagian kosong:** kalimat dengan ___ dan 4 pilihan;
     - **susun kalimat:** potongan kalimat contoh diacak, lalu user mengetuk potongan sesuai urutan;
     - **pilih arti:** satu kalimat contoh dengan 4 terjemahan bahasa Inggris. Pengecohnya terjemahan kalimat
       contoh pola lain di level yang sama.
  3. **"Lesson complete"** dengan skornya.
- **Progres** di-sync ke backend kalau user sudah login, sama seperti Vocabulary.
- **Baris Grammar di Home** menampilkan progres N5 yang asli, menggantikan angka 12/80 hasil hard-code.
  "Patterns learned" berarti jumlah pola di lesson yang sudah selesai, sama seperti "words learned" di
  Vocabulary.
- **Materi N5 sampai N1** ditulis oleh Claude (keputusan user: pilihan A), satu file per level. Dikerjakan
  bertahap: aplikasi dan N5 lebih dulu, lalu N4, N3, N2, N1, masing-masing dicek user sebelum level berikutnya.

## Non-goals

- Review berkala (SRS).
- Penjelasan dalam bahasa Indonesia, sama seperti Vocabulary.
- File audio rekaman. Suara memakai TTS HP.
- Memasukkan lesson ke jalur pulau.
- Perubahan backend atau prod.

## Anti-goals

Hal-hal yang membuat fitur ini gagal walaupun secara teknis berjalan:

- **Kanji tampil tanpa hiragana**, di mana pun. Aturan tetap dari user.
- **Kode Kanji atau Vocabulary rusak atau berubah perilaku.**
- **Soal bisa dijawab tanpa paham grammar-nya.** Contohnya dua pilihan yang sama-sama benar, atau pilihan yang
  ketahuan dari bentuk tulisannya.

## Constraints

- **Aturan kanji + hiragana:** setiap kanji di kalimat contoh, soal, maupun pilihan memiliki furigana. Ada tes
  otomatis yang menolak file materi kalau ada kanji di luar markup furigana.
- **Romaji:** tampil di kalimat contoh.
- **Pemisahan dari Kanji/Vocabulary:**
  - Kode Grammar ada di `lib/features/grammar/`.
  - Kode Kanji di `lib/features/learn/` tidak disentuh sama sekali.
  - Kode Vocabulary hanya disentuh untuk satu hal: penyimpanan progres dibuat bisa dipakai bersama. Perilaku dan
    tes Vocabulary tidak berubah.
  - Di `home_screen.dart` hanya ditambah cabang untuk baris Grammar, seperti baris Vocabulary.
- **Sync** memakai tabel yang sama, `user_lesson_progress`. Id lesson-nya `grammar-n<level>-l<n>`. Id baris
  memakai UUIDv5 yang sama dengan Vocabulary.
- **Credit:** materi buatan Claude, jadi tidak perlu credit dataset.

## Approaches

- **Dipilih: halaman daftar lesson sendiri, dengan pola yang sama seperti Vocabulary.**
- Grammar dimasukkan ke island Kanji. **Ditolak:** bertentangan dengan rencana island gabungan dan pasti
  mengubah kode Kanji.
- Materi diambil dari server. **Ditolak:** backend harus diubah, dan prod belum boleh disentuh.
- Materi dari sumber terbuka (Tatoeba) atau dari user. **Ditolak oleh user:** user memilih materi ditulis Claude.

## Data

Satu file per level: `assets/data/grammar_n5.json` … `grammar_n1.json`. Level yang filenya belum ada tidak
ditampilkan. Setiap file berisi daftar pola, dalam urutan belajar:

```json
{
  "id": "te-mo-ii",
  "pattern": "〜てもいいです",
  "meaning": "may I…? / it's okay to…",
  "form": "Verb て-form + もいいです",
  "note": "Asks or gives permission. Add か to ask.",
  "examples": [
    {
      "ja": "{写真|しゃしん}を / {撮|と}っても / いいですか。",
      "romaji": "shashin o / tottemo / ii desu ka",
      "en": "May I take a photo?"
    }
  ],
  "blank": {
    "ja": "ここで たばこを ___ もいいですか。",
    "options": ["{吸|す}って", "{吸|す}う", "{吸|す}った", "{吸|す}わ"],
    "answer": 0
  }
}
```

- **Furigana:** ditulis sebagai `{kanji|kana}`. Teks Jepang lain harus kana atau tanda baca.
- **Pemisah `/`:** membagi kalimat contoh menjadi potongan untuk soal susun kalimat. Pemisah ini tidak tampil di
  layar.
- **Romaji ditulis manual.** Partikel は/へ (wa/e) dan jeda antarkata tidak bisa ditebak dari kana. Potongan
  romaji mengikuti `/` di kalimat Jepang.
- **Validasi otomatis untuk setiap file:**
  - id unik;
  - setiap pola punya minimal 2 contoh;
  - setiap kanji ada di dalam `{|}`;
  - jumlah potongan romaji sama dengan jumlah potongan Jepang;
  - soal kosong punya tepat satu `___`, 4 pilihan berbeda, dan jawaban yang valid.
- **Lesson:** 4 pola per lesson, satu level per lesson, dengan id `grammar-n5-l1` dan seterusnya. Lesson terakhir
  di suatu level boleh berisi kurang dari 4 pola.

## Lesson

- **Tampilan furigana:** cara baca kecil di atas kanji. Kalimat panjang turun ke baris berikutnya dengan rapi,
  tanpa memotong satu kata di tengah.
- **🔊:** membacakan versi kana dari kalimat, jadi tidak ada kanji yang dibaca salah oleh TTS. Kalau suara Jepang
  tidak tersedia, lesson tetap bisa diselesaikan, karena romaji sudah tampil.
- **Soal susun kalimat:**
  - Potongan yang sudah diketuk pindah ke baris jawaban. Mengetuk potongan di baris jawaban mengembalikannya.
  - Jawaban dicek setelah semua potongan terpakai.
  - Kalau dua potongan sama persis, urutan mana pun dianggap benar.
- **Soal pilih arti:** pengecohnya diambil dari terjemahan kalimat lain di level yang sama, dan tidak boleh sama
  dengan jawaban yang benar.
- **Skor:** jumlah benar dibagi jumlah soal. Keluar dari halaman hasil lewat X atau tombol back tetap menyimpan
  skor, sama seperti Vocabulary.

## Progres dan sync

- `VocabProgress` dijadikan penyimpanan progres yang dipakai bersama, dengan parameter jenis lesson
  (`vocab`/`grammar`). Bagian yang mengikuti parameter itu: key penyimpanan, filter id saat pull, dan cursor
  `since`.
- Aturan merge, antrean tulis, penanganan baris yang ditolak server, dan pemisahan per akun sama dengan
  Vocabulary.
- Vocabulary memakai `kind: 'vocab'` dengan key lama, jadi progres yang sudah ada tidak hilang.

## Layout

Daftar lesson di halaman Grammar:

```
 Grammar                         12 / 80 patterns learned
 N5                                              12 / 80
 ▶ Lesson 1   〜です · 〜は〜 · 〜か · 〜も        4 patterns · done 11/12
 ▶ Lesson 2   〜の · これ/それ · …               4 patterns · continue
```

Kartu pola:

```
 〜てもいいです
 may I…? / it's okay to…
 Form: Verb て-form + もいいです
 Asks or gives permission. Add か to ask.

  しゃしん   と
  写真  を 撮っても いいですか。          🔊
  shashin o tottemo ii desu ka
  May I take a photo?
```

## Left to the builder

- Warna dan ikon mengikuti gaya Vocabulary dan Home.
- Bentuk widget furigana, selama aturan wrap di atas terpenuhi.
- Pengacakan urutan soal di dalam lesson.
- **Materi N5:** sekitar 80 pola, dengan urutan mengikuti silabus N5 yang umum.
