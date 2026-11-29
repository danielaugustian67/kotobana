# Lesson Reading: design

## Intent

Di Home sudah ada baris **Reading** ("Short stories, signs and messages"), tapi isinya masih "Coming soon".
Baris itu harus membuka latihan membaca N5 → N1: bacaan pendek dalam tulisan Jepang, lalu soal pemahaman.

Yang dilatih adalah membaca tulisan Jepang, bukan romaji. Karena itu, romaji dan terjemahan disembunyikan, dan
baru dibuka kalau user mengetuk kalimatnya (keputusan user: pilihan A). Sesuai aturan user, furigana selalu tampil.

Reading berdiri sendiri, sama seperti Vocabulary dan Grammar, dan tidak mengganggu fitur lain.

## Goals

- **Halaman Reading:** daftar lesson per level N5 → N1, dengan progres "x / y passages read". Semua lesson
  langsung terbuka. Lesson pertama yang belum selesai ditandai *continue*.
- **Satu lesson berisi satu bacaan.** Jenisnya bergantian: cerita pendek, tanda atau pengumuman, pesan atau
  email, menu atau jadwal. Untuk N5, panjangnya 3–6 kalimat.
- **Alur lesson:**
  1. **Bacaan.** Judul dan jenisnya, lalu kalimat demi kalimat dengan furigana.
     - Ketuk kalimat untuk membuka romaji dan arti bahasa Inggrisnya. Ketuk lagi untuk menutupnya.
     - Setiap kalimat punya tombol 🔊.
  2. **Soal:** 3–4 soal pemahaman, dengan pertanyaan dan 4 pilihan dalam bahasa Inggris. Selama soal berjalan,
     bacaan tetap bisa dilihat. Setelah menjawab, kalimat yang berisi jawabannya ditandai.
  3. **"Lesson complete"** dengan skornya.
- **Progres** di-sync ke backend kalau user sudah login, sama seperti Grammar.
- **Baris Reading di Home** menampilkan progres N5 yang asli, menggantikan angka 3/40 hasil hard-code.
- **Materi N5 sampai N1** ditulis Claude. Dikerjakan bertahap: aplikasi dan 20 bacaan N5 lebih dulu, lalu N4, N3,
  N2, N1, masing-masing dicek user sebelum level berikutnya.

## Non-goals

- Mode tanpa furigana.
- Soal dalam bahasa Jepang (gaya ujian JLPT).
- Kamus per kata (ketuk kata untuk melihat artinya).
- File audio rekaman. Suara memakai TTS HP.
- Memasukkan lesson ke jalur pulau.
- Perubahan backend atau prod.

## Anti-goals

Hal-hal yang membuat fitur ini gagal walaupun secara teknis berjalan:

- **Kanji tampil tanpa hiragana**, di mana pun.
- **Romaji atau terjemahan terlihat sebelum diketuk.** Kalau itu terjadi, latihan membacanya hilang.
- **Soal bisa dijawab tanpa membaca.** Contohnya pilihan yang jelas konyol, atau jawaban yang bisa ditebak dari
  pengetahuan umum.
- **Kode Kanji, Vocabulary, atau Grammar rusak atau berubah perilaku.**

## Constraints

- **Aturan kanji + hiragana:** setiap kanji di judul dan di kalimat memiliki furigana. Ada tes otomatis yang
  menolak file materi kalau ada kanji di luar markup furigana.
- **Pemisahan:**
  - Kode Reading ada di `lib/features/reading/`.
  - Reading boleh memakai ulang dari Grammar, tanpa mengubahnya: `rubiesOf`, `plainOf`, `kanaOf`, `Furigana`,
    dan `inlineReadings`.
  - Progres memakai `VocabProgress(kind: 'reading')`. Kode Vocabulary tidak diubah, karena parameter `kind`
    sudah ada.
  - `lib/features/learn/` dan `lib/features/kanji/` tidak disentuh.
  - Di `home_screen.dart` hanya ditambah cabang untuk baris Reading.
- **Sync** memakai tabel yang sama, `user_lesson_progress`, dengan id lesson `reading-n<level>-l<n>`.
- **Bahasa UI:** Inggris.

## Approaches

- **Dipilih: meniru Grammar.** Halaman daftar lesson sendiri, materi berupa file JSON per level, dan furigana
  serta progres memakai yang sudah ada.
- Romaji dan terjemahan selalu tampil (pilihan B). **Ditolak:** soal bisa dijawab tanpa membaca tulisan Jepang.
- Romaji selalu tampil, hanya terjemahan yang tersembunyi (pilihan C). **Ditolak:** mata tetap membaca romaji,
  bukan tulisan Jepang.
- Materi diambil dari server. **Ditolak:** backend harus diubah, dan prod belum boleh disentuh.

## Data

Satu file per level: `assets/data/reading_n5.json` … `reading_n1.json`. Level yang filenya belum ada tidak
ditampilkan. Setiap file berisi daftar bacaan, dalam urutan belajar:

```json
{
  "id": "bakery-sign",
  "type": "sign",
  "title": "パンやの お{知|し}らせ",
  "sentences": [
    {
      "ja": "{毎朝|まいあさ} {七時|しちじ}に {開|あ}きます。",
      "romaji": "maiasa shichiji ni akimasu.",
      "en": "We open at seven every morning."
    }
  ],
  "questions": [
    {
      "q": "What time does the bakery open?",
      "options": ["At seven", "At eight", "At nine", "At ten"],
      "answer": 0,
      "from": 0
    }
  ]
}
```

- **`type`** salah satu dari `story`, `sign`, `message`, `schedule`. Di layar ditulis Story, Sign, Message,
  Schedule.
- **`title`** dalam bahasa Jepang dengan furigana. Di bawahnya tidak ada judul bahasa Inggris, supaya judul juga
  ikut dibaca.
- **Spasi antarfrasa boleh dipakai**, seperti buku bacaan pemula, supaya kalimat bisa turun baris dengan rapi.
- **`from`** adalah nomor kalimat (mulai dari 0) yang berisi jawaban. Kalimat itu ditandai setelah soal dijawab.
- **Validasi otomatis untuk setiap file:**
  - id unik;
  - `type` valid;
  - setiap kanji di `title` dan `ja` ada di dalam `{|}`;
  - setiap bacaan punya 2–8 kalimat dan 3–4 soal;
  - setiap soal punya 4 pilihan berbeda, `answer` dan `from` yang valid.
- **Lesson:** satu bacaan per lesson, dengan id `reading-n5-l1` dan seterusnya, mengikuti urutan di file.

## Lesson

- **Tahap baca:**
  - Kalimat tampil berurutan, masing-masing dalam satu kotak yang bisa diketuk.
  - Kalimat yang diketuk membuka romaji dan arti bahasa Inggris di bawahnya.
  - Tombol 🔊 membacakan versi kana dari kalimat.
  - Tombol **Start questions** ada di bawah.
- **Tahap soal:**
  - Pertanyaan dan 4 pilihan tampil di bagian atas layar.
  - Bacaan tetap terlihat di bawahnya dan masih bisa diketuk.
  - Setelah menjawab: pilihan yang benar hijau, pilihan salah yang diketuk merah, dan kalimat `from` di bacaan
    ditandai.
  - Pilihan diacak urutannya.
- **Skor:** jumlah benar dibagi jumlah soal. Keluar dari halaman hasil lewat X atau tombol back tetap menyimpan
  skor, sama seperti Grammar.
- **Tanpa suara Jepang:** lesson tetap bisa diselesaikan.

## Layout

Daftar lesson di halaman Reading:

```
 Reading                              3 / 20 passages read
 N5                                                 3 / 20
 ▶ Lesson 1   パンやの お知（し）らせ        Sign · done 3/3
 ▶ Lesson 2   わたしの かぞく                 Story · continue
```

Lesson, tahap baca:

```
 Sign
      し
 パンやの お知らせ

 ┌──────────────────────────────────────┐
 │ まいあさ しちじ  あ                  🔊 │
 │ 毎朝   七時 に 開きます。              │
 │ maiasa shichiji ni akimasu.          │  ← tampil setelah diketuk
 │ We open at seven every morning.      │
 └──────────────────────────────────────┘
 ┌──────────────────────────────────────┐
 │ …                                 🔊 │
 └──────────────────────────────────────┘
            [ Start questions ]
```

## Calls I made (Claude)

- **20 bacaan N5:** angka 40 di Home adalah contoh dari mockup.
- **Soal dan pilihan dalam bahasa Inggris**, karena user N5 belum bisa membaca soal berbahasa Jepang.
- **Judul tanpa terjemahan bahasa Inggris.**
- **Membuka romaji/terjemahan tidak mengurangi skor.**

## Left to the builder

- Warna, ikon, dan bentuk kotak kalimat mengikuti gaya Grammar dan Home.
- Bentuk penanda kalimat `from`.
- Urutan dan tema materi N5, selama jenisnya bergantian dan kosakatanya tingkat N5.
