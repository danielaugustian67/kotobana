# Lupa password, hapus akun, sync progress, UUID: design

## Intent

Kotobana adalah redesign dari Nihondx (`../Previous-app`), yang dulu memakai Supabase.
Backend Go ini menggantikan Supabase. Fitur akun dan sync harus setara dengan aplikasi lama,
supaya aplikasi baru bisa memakai ulang sync engine lama (`Previous-app/lib/features/sync/`)
dan cukup mengganti lapisan `SyncRemote`-nya.

## Goals

1. **Lupa password**: kode 6 digit dikirim lewat email (Brevo SMTP), lalu dipakai untuk mengganti password.
2. **Hapus akun**: menghapus user beserta semua datanya.
3. **Sync progress**: 9 tabel yang sama dengan `Previous-app/supabase/migrations`, dengan aturan konflik yang sama.
4. **ID user pakai UUID**, seperti `auth.users.id` di Supabase.

## Non-goals

- Konfirmasi email saat daftar. Aplikasi lama punya, tapi tidak diminta.
- Tabel `profiles` / `display_name`.
- Migrasi data dari Supabase. Database VPS masih kosong (0 user, dicek 2026-11-21).
- Sync engine dan database lokal di aplikasi Flutter baru. Itu pekerjaan terpisah.
- Storage atau file user. Aplikasi lama juga belum punya.

## Anti-goals

- Respons yang membocorkan apakah sebuah email terdaftar (lupa password dan login).
- Kode reset yang bisa ditebak dengan brute force.
- Satu user membaca atau menulis data user lain lewat sync.

## Constraints

- Go stdlib + pgx (sudah ada). Tidak ada dependency baru: email pakai `net/smtp`.
- Postgres 18 di VPS (`gen_random_uuid()` sudah bawaan).
- Container API dibatasi 128 MB / 0.25 CPU.
- Skema diterapkan saat start (`CREATE … IF NOT EXISTS`). Tabel `users`/`sessions` lama (BIGINT, kosong)
  di-drop manual sekali saat deploy.

## Approaches (sync)

- **A. Endpoint per tabel, mengikuti pola lama.** *Dipilih user.* Nama kolom dan aturan konflik
  sama dengan Supabase, jadi sync engine lama bisa dipakai lagi. Kalau satu tabel gagal, tabel lain tetap jalan.
  Biayanya 9+9 request per sync.
- B. Satu endpoint batch. Request lebih sedikit, tapi sync engine harus ditulis ulang dan
  error per tabel harus ditangani sendiri.
- C. Satu dokumen JSON per user. Dibuang: aturan konflik per baris jadi tidak bisa dipakai.

Email: **Brevo SMTP**. User sudah punya akun. Pengirim `noreply@studiodesign.live`.

## API

Semua endpoint di bawah, kecuali `forgot`/`reset`, butuh `Authorization: Bearer <token>`.
Error tetap `{"error": "<code>"}`.

| Method | Path | Body | Respons |
|---|---|---|---|
| POST | `/auth/password/forgot` | `{"email"}` | `204` selalu |
| POST | `/auth/password/reset` | `{"email","code","password"}` | `200 {"token","user"}` / `400 invalid_code` / `400 weak_password` |
| DELETE | `/me` | none | `204` |
| POST | `/sync/{table}` | `{"rows":[…]}` | `200 {"count":n}` / `400 invalid_rows` / `404 unknown_table` |
| GET | `/sync/{table}?since=&offset=&limit=` | none | `200 [rows…]` |

`user.id` di semua respons auth menjadi string UUID.

### Lupa password

- `forgot`: email dinormalisasi seperti saat login. Kalau user ada, buat kode 6 digit (`crypto/rand`),
  simpan **hash**-nya di `password_resets` (satu baris per user, upsert, berlaku 15 menit),
  lalu kirim email **di goroutine**. Per akun per 24 jam: maksimal 5 kode dan 5 tebakan salah.
  Minta kode baru **tidak** mereset tebakan salah (temuan review: tanpa ini tebakan jadi tak terbatas). Respons selalu `204`, supaya waktu respons dan jawabannya sama
  untuk email terdaftar maupun tidak.
  Pengiriman ulang ke user yang sama ditolak diam-diam kalau kode sebelumnya dibuat < 60 detik lalu.
- `reset`: password divalidasi dulu (8–128 karakter). Lalu cari baris reset lewat email.
  Kalau tidak ada, kedaluwarsa, atau `attempts >= 5`, jawab `invalid_code`.
  Bandingkan hash dengan constant-time. Kalau salah, `attempts + 1` dan jawab `invalid_code`.
  Kalau benar, dalam satu transaksi: set `password_hash`, hapus **semua** session user,
  hapus baris reset. Setelah itu buat session baru dan kembalikan `{token,user}`, sama seperti login.
- Akun yang hanya pakai Google boleh memakai alur ini untuk menambahkan password.
- Aplikasi lama punya dua langkah (verifikasi kode, lalu set password). Di sini satu request.
  UI aplikasi tetap bisa memakai dua layar, karena kode baru dikirim bersama password.

### Hapus akun

`DELETE FROM users WHERE id = $1`. Semua tabel memakai `ON DELETE CASCADE` ke `users`,
jadi session, reset, dan semua data sync ikut terhapus. Tidak minta password lagi (sama dengan aplikasi lama).

### Sync

- `{table}` adalah salah satu dari: `user_bookmarks`, `user_srs_cards`, `user_lesson_progress`, `user_settings`,
  `user_daily_stats`, `user_review_logs`, `user_exercise_attempts`, `user_game_scores`, `user_streak_freezes`.
- **Push**: query `INSERT … SELECT … FROM jsonb_to_recordset($2) … ON CONFLICT … WHERE <aturan>`
  disalin dari `sync_push_*` di `20261010000124_sync_push_rpcs.sql`, dengan `(select auth.uid())` diganti `$1`.
  `user_id` selalu dari session, tidak pernah dari body.
  Batas body push 1 MB (batch 500 baris engine lama ~150–300 KB), dan kolom teks/jsonb dibatasi ukurannya di skema. Endpoint lain tetap 64 KB.
  Error Postgres kelas `22` (data tidak valid, termasuk `client_updated_at` > 24 jam di masa depan)
  dan `23` (check/unique) dijawab `400 invalid_rows`.
- **Pull**: `SELECT * … WHERE user_id = $1 AND ($2 IS NULL OR updated_at > $2) ORDER BY updated_at, <keys> OFFSET LIMIT`
  dikembalikan sebagai array JSON (`json_agg`). Kolomnya sama dengan Supabase, termasuk `user_id`.
  `limit` default 1000, maksimal 1000. `since` harus format RFC 3339. Kalau tidak, jawab `400 bad_request`.
  Kolom urutan (tie-break) per tabel, sama dengan `order:` di engine lama: primary key setelah `user_id`.

## Schema

- `users(id uuid pk default gen_random_uuid(), email unique, password_hash, google_sub unique, created_at)`.
- `sessions(token_hash pk, user_id uuid → users cascade, expires_at)`.
- `password_resets(user_id uuid pk → users cascade, code_hash, created_at, expires_at, attempts)`.
- 9 tabel sync, trigger `set_updated_at`, dan index `(user_id, updated_at)`, disalin dari
  `20261010000055_init_sync_core.sql` dengan `auth.users` diganti `users`.
  `card_type` check memakai daftar terbaru (`20261013111949`). Tanpa RLS dan grant,
  karena akses dibatasi oleh Go (`WHERE user_id = $1`).

## Pembersihan harian

Goroutine di `main` menjalankan pembersihan saat start, lalu setiap 24 jam:
menghapus tombstone > 30 hari (bookmarks, srs_cards, lesson_progress, sama dengan `purge_deleted_rows`),
session kedaluwarsa, dan baris reset kedaluwarsa. Pengganti `pg_cron`.

## Config (env baru)

`SMTP_HOST` (default `smtp-relay.brevo.com`), `SMTP_PORT` (default `587`), `SMTP_USER`, `SMTP_PASS`,
`MAIL_FROM` (contoh `Kotobana <noreply@studiodesign.live>`). Semuanya ditambahkan ke `compose.prod.yml`.
Kalau `SMTP_USER` kosong (development lokal), email tidak dikirim. Kode resetnya ditulis ke log,
dan saat start ada peringatan di log. *(Keputusanku.)*

## Perubahan di luar backend

- `lib/core/api/auth_api.dart`: `AuthUser.id` diubah dari `int` ke `String`, karena parsing-nya akan rusak kalau tidak diubah.

## Tes

Tes yang sudah ada (`TestAuthFlow`, butuh `TEST_DATABASE_URL`) diperluas:
reset dengan kode salah, kode benar, dan kode benar yang ditolak setelah 5 percobaan gagal; hapus akun ikut menghapus data sync;
push dan pull per aturan konflik (LWW, `reps`, status pelajaran, append-only idempoten);
user B tidak bisa melihat data user A. Mailer berupa `func` yang di-inject (seperti `GoogleVerifier`),
jadi tes bisa menangkap kodenya.

## Development (env-dev)

Dev stack terpisah di VPS (`~/apps/kotobana-dev`, `compose.dev.yml`, `.env.development`), dengan database dan API sendiri.
API-nya bisa diakses di `https://kotobana-api-dev.studiodesign.live` (port `127.0.0.1:18082`).
Tes dijalankan di container golang pada jaringan yang sama, dengan database `kotobana_test`.
Tanpa SSH tunnel, sesuai permintaan user. SMTP dev kosong, jadi kode reset hanya muncul di log.

## Deploy

1. Isi env SMTP di `~/apps/kotobana/.env.production`.
2. `DROP TABLE sessions, users` di VPS (masih kosong).
3. Upload kode, lalu `docker compose … up -d --build`.

## Diserahkan ke builder

Struktur file dalam package `httpapi`, teks email, nama fungsi, dan detail tes.
