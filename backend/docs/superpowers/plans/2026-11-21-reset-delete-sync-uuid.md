# Lupa password, hapus akun, sync, UUID: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Backend Go menggantikan Supabase dari aplikasi lama: user UUID, lupa password lewat kode email (Brevo), hapus akun, dan push/pull sync untuk 9 tabel dengan aturan konflik lama.

**Architecture:** Skema diterapkan saat start dari `internal/database/schema.sql` (embed). Handler baru ada di `internal/httpapi`, mengikuti pola yang sudah ada (`readJSON`, `fail`, `issue`, `authUser`). Query push disalin dari RPC Supabase dengan `auth.uid()` diganti `$1`. Pengiriman email lewat `func` yang di-inject, sama seperti `GoogleVerifier`.

**Tech Stack:** Go 1.27 stdlib (`net/http`, `net/smtp`, `embed`), pgx v5 stdlib, Postgres 18.

**Spec:** `docs/superpowers/specs/2026-11-21-reset-delete-sync-uuid-design.md`

## Global Constraints

- Tidak ada dependency Go baru.
- Error body tetap `{"error":"<code>"}`. Code: `invalid_code`, `weak_password`, `invalid_rows`, `unknown_table`, `bad_request`, `unauthorized`.
- Kode reset 6 digit, berlaku 15 menit, maksimal 5 percobaan, minta ulang paling cepat 60 detik. Simpan hash-nya saja.
- `forgot` selalu menjawab `204`, dan email dikirim di goroutine.
- Body push sync maksimal 4 MB (`4 << 20`), endpoint lain tetap `maxBodyBytes` (64 KB).
- Pull `limit` default 1000, maksimal 1000.
- `user_id` sync hanya diambil dari session.
- Purge: tombstone (`deleted_at`) lebih dari 30 hari di `user_bookmarks`, `user_srs_cards`, `user_lesson_progress`, ditambah session dan reset yang kedaluwarsa. Berjalan saat start, lalu setiap 24 jam.
- Env: `SMTP_HOST` (default `smtp-relay.brevo.com`), `SMTP_PORT` (default `587`), `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM`.
- Folder ini **bukan git repo**: langkah commit dilewati. Setiap task selesai kalau `go vet ./...` dan tesnya hijau.

## Review Focus

1. **Body push yang rusak** (`rows` bukan array, tipe kolom salah, `card_type` tidak dikenal) harus dijawab `400 invalid_rows`, bukan `500`. Engine lama membiarkan tabel itu pending dan mencoba lagi. Tes ada di Task 4.
2. **Nilai `since` yang diberikan kembali oleh engine** (string `updated_at` dari respons pull, dengan mikrodetik dan offset) harus tidak memunculkan lagi baris yang sudah terbaca. Kalau `since` tidak valid, jawab `400`. Tes ada di Task 4.
3. **`user_id` milik user lain di dalam baris push** harus diabaikan. Barisnya tetap masuk ke akun pengirim. Tes ada di Task 4.
4. **Email dengan huruf besar atau spasi** di `forgot` dan `reset` (`"  Rin@Example.com "`) harus dianggap akun yang sama. Tes ada di Task 2.
5. **Token lama setelah reset password dan setelah hapus akun** harus dijawab `401` di `/me`. Tes ada di Task 2 dan Task 3.

---

### Task 0: Dev stack di VPS (env-dev)

Tidak ada Postgres atau Docker di PC, dan user tidak mau SSH tunnel. Dev stack terpisah dijalankan di VPS sebagai deploy-daniel dari `~/apps/kotobana-dev`. Project compose-nya otomatis bernama `kotobana-dev`, jadi container dan volume-nya tidak bentrok dengan produksi. Tes dijalankan di dalam container golang di jaringan yang sama.

**Files:**
- Create: `compose.dev.yml`
  - `db`: `postgres:18-alpine` dari registry, `POSTGRES_USER/DB: kotobana`, `POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:?}`, volume `pgdata`, healthcheck seperti produksi, `mem_limit: 128m`, `cpus: 0.25`, tanpa port ke host.
  - `api`: `build: .`, env sama dengan produksi ditambah `SMTP_*`/`MAIL_FROM` opsional, `ports: ["127.0.0.1:18082:8080"]`, `mem_limit: 64m`, `cpus: 0.25`.
  - `test` (`profiles: [test]`): image `10.3.11.234:5000/golang:1.27-alpine`, `working_dir: /src`, `volumes: [.:/src:ro, gomod:/go/pkg/mod, gocache:/root/.cache/go-build]`, env `CGO_ENABLED=0`, `TEST_DATABASE_URL=postgres://kotobana:${POSTGRES_PASSWORD}@db:5432/kotobana_test?sslmode=disable`, `command: go test ./...`, `depends_on: db healthy`, `mem_limit: 768m`.
  - Komentar di atas file berisi perintah upload dan perintah tes (lihat Step 3).
- Create: `dev-initdb.sql` → `CREATE DATABASE kotobana_test;`, di-mount ke `db` di `/docker-entrypoint-initdb.d/`. Tes memakai database terpisah, jadi `TRUNCATE` tidak menghapus data dev.
- Create: `.env.development.example` (`POSTGRES_PASSWORD=`, `SMTP_USER=`, `SMTP_PASS=`, `MAIL_FROM=`). `.env.development` asli hanya ada di VPS dengan password acak.
- Modify: `.dockerignore` (tambah `docs/`)
- Modify (VPS): `/etc/caddy/Caddyfile`. Tambah block `kotobana-api-dev.studiodesign.live { encode zstd gzip; reverse_proxy 127.0.0.1:18082 }`. Backup dulu, validate, baru reload, sama seperti sebelumnya. **Butuh A record `kotobana-api-dev` → `43.134.103.221` dari user.**

- [ ] **Step 1:** Buat file di atas. Upload ke `~/apps/kotobana-dev` (tar tanpa `*.exe`, `*.db`, `.env*` kecuali `.env.development.example`, dan `docs/`), lalu chown ke deploy-daniel. Buat `.env.development` di VPS dengan `POSTGRES_PASSWORD` acak (`openssl rand -hex 24`), mode 600.
- [ ] **Step 2:** `docker compose -f compose.dev.yml --env-file .env.development up -d --build`, lalu `curl 127.0.0.1:18082/health` → `{"status":"ok"}`.
- [ ] **Step 3:** Sebelum mengubah kode apa pun, jalankan `docker compose -f compose.dev.yml --env-file .env.development run --rm test go test -v ./...`. `TestAuthFlow` harus PASS, bukan SKIP. Ini membuktikan setup-nya jalan.
- [ ] **Step 4:** Kalau DNS sudah aktif, tambahkan block Caddy, lalu `curl https://kotobana-api-dev.studiodesign.live/health` → 200.

**Siklus tes di semua task berikutnya:** upload ulang kode ke `~/apps/kotobana-dev` (Step 1 tanpa `.env.development`), lalu jalankan perintah Step 3. Perintah "Jalankan `go test ./...`" di bawah berarti siklus ini. `go vet ./...` boleh dijalankan lokal di PC.

### Task 1: Skema UUID, tabel sync, purge

**Files:**
- Create: `internal/database/schema.sql`
- Modify: `internal/database/database.go` (ganti const `schema` dengan `//go:embed schema.sql`, tambah `Purge`, `IsInvalidData`)
- Modify: `internal/httpapi/auth_handlers.go`, `session.go` (`user.ID` jadi `string`, query `RETURNING id::text`, `SELECT u.id::text`)
- Modify: `internal/httpapi/server_test.go` (helper tes bersama, `TRUNCATE users CASCADE`)
- Modify: `D:\Project\kotobana\lib\core\api\auth_api.dart` (`final String id;`, `j['id'] as String`)

**Interfaces:**
- Produces: `database.Purge(db *sql.DB) error`; `database.IsInvalidData(err error) bool` (true untuk SQLSTATE kelas `22` dan `23`); `type user struct{ ID string \`json:"id"\`; Email string \`json:"email"\` }`.
- Produces (tes): `newTestServer(t *testing.T) (call callFunc, mails <-chan sentMail)`. Isinya: buka `TEST_DATABASE_URL`, `TRUNCATE users CASCADE`, server dengan Google verifier palsu (seperti sekarang) dan mailer palsu yang mengirim `sentMail{To, Subject, Body string}` ke channel ber-buffer. `callFunc` adalah closure `call` yang sudah ada, dengan signature `func(method, path, token string, body any, want int) any` (hasilnya `any`, karena pull mengembalikan array).

`schema.sql` berisi:
- `users` (id `uuid primary key default gen_random_uuid()`), `sessions` (`user_id uuid`), dan `password_resets(user_id uuid primary key references users on delete cascade, code_hash text not null, created_at timestamptz not null default now(), expires_at timestamptz not null, attempts int not null default 0)`.
- Dari `Previous-app/supabase/migrations/20261010000055_init_sync_core.sql`: `set_updated_at()`, 9 tabel `user_*`, trigger, dan index. `auth.users` diganti `users`. Tanpa `profiles`, RLS, atau grant. `card_type` check memakai daftar `20261013111949`.
- Semuanya idempoten: `create table if not exists`, `create or replace function`, `create or replace trigger`, `create index if not exists` dengan nama eksplisit.

- [ ] **Step 1: Tes gagal.** Di `TestAuthFlow`, pastikan `user.id` dari register cocok dengan regex UUID `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$` dan sama dengan `id` dari `/me`. Tambah `TestPurge`: masukkan bookmark dengan `deleted_at = now() - 31 days` dan satu dengan `now() - 29 days`, serta session dengan `expires_at` kemarin. Setelah `Purge`, hanya bookmark 29 hari yang tersisa, dan session-nya hilang.
- [ ] **Step 2:** Jalankan `go test ./internal/...` (dengan `TEST_DATABASE_URL`). Harus FAIL, karena id-nya masih angka dan `Purge` belum ada.
- [ ] **Step 3:** Implementasi sesuai di atas. Saat `Open` dipanggil dua kali berturut-turut, skema tidak boleh error.
- [ ] **Step 4:** Jalankan `go vet ./... && go test ./...`. Harus PASS. Jalankan juga `flutter analyze lib/core/api/auth_api.dart` di `D:\Project\kotobana`, harus tanpa error.

### Task 2: Lupa password

**Files:**
- Create: `internal/mail/mail.go`
- Create: `internal/httpapi/password_handlers.go`
- Modify: `internal/auth/token.go` (tambah `NewCode`)
- Modify: `internal/httpapi/server.go` (`New` menerima mailer, route baru)
- Modify: `internal/config/config.go`, `cmd/api/main.go`, `compose.prod.yml`
- Test: `internal/httpapi/password_test.go`, `internal/auth/password_test.go`

**Interfaces:**
- Produces: `type mail.Sender func(to, subject, body string) error`; `mail.NewSMTP(host, port, user, pass, from string) mail.Sender`. Kalau `user == ""`, kembalikan sender yang hanya `log.Printf` (body berisi kode), dan `main` mencatat peringatan saat start. Selain itu, pakai `smtp.SendMail(host+":"+port, smtp.PlainAuth("", user, pass, host), from, []string{to}, msg)` dengan header `From`, `To`, `Subject`, dan `Content-Type: text/plain; charset=UTF-8`.
- Produces: `auth.NewCode() string`, yaitu 6 digit desimal dari `crypto/rand` (`rand.Int(rand.Reader, big.NewInt(1e6))`, di-pad `%06d`).
- Produces: `httpapi.New(db *sql.DB, verifyGoogle auth.GoogleVerifier, sendMail mail.Sender) *Server`.
- Config: `SMTPHost, SMTPPort, SMTPUser, SMTPPass, MailFrom string`, dengan default sesuai Global Constraints.
- `compose.prod.yml` `api.environment`: `SMTP_USER: ${SMTP_USER:-}`, `SMTP_PASS: ${SMTP_PASS:-}`, `MAIL_FROM: ${MAIL_FROM:-}`.

Handler:
- `POST /auth/password/forgot {"email"}`: email dinormalisasi dengan `strings.ToLower(strings.TrimSpace(...))` seperti `login`. Lakukan satu statement `INSERT INTO password_resets … SELECT id, $2, now() + interval '15 minutes' FROM users WHERE email = $1 ON CONFLICT (user_id) DO UPDATE SET code_hash=…, created_at=now(), expires_at=…, attempts=0 WHERE password_resets.created_at < now() - interval '60 seconds' RETURNING user_id`. Kalau ada baris yang kembali, jalankan `go s.sendMail(...)` (error dicatat di log). Respons selalu `204`, kecuali body rusak (`400 bad_request`).
  Teks email (keputusanku): subject `Kode reset password Kotobana`, body `Kode reset password kamu: 123456\n\nBerlaku 15 menit. Abaikan email ini kalau kamu tidak memintanya.`
- `POST /auth/password/reset {"email","code","password"}`: validasi password dulu (`weak_password`, sama dengan `register`). Dalam satu transaksi, ambil baris reset milik email itu dengan `FOR UPDATE`. Kalau tidak ada, `expires_at <= now()`, atau `attempts >= 5`, jawab `invalid_code`. Kalau hash salah (`subtle.ConstantTimeCompare` terhadap `auth.HashToken(code)`), `attempts + 1`, commit, lalu `invalid_code`. Kalau benar, update `password_hash`, `DELETE FROM sessions WHERE user_id`, hapus baris reset, commit, lalu `s.issue(w, 200, user)`.

- [ ] **Step 1: Tes gagal.**
  - `TestNewCode`: 100 kode, masing-masing cocok dengan `^\d{6}$`.
  - `TestPasswordReset`:
    - register `rin@example.com`. `forgot` dengan `"  Rin@Example.com "` menjawab 204, dan dalam 2 detik ada mail di channel ke `rin@example.com` dengan kode 6 digit di body.
    - `forgot` untuk `nobody@example.com` menjawab 204, tanpa mail dalam 300 ms.
    - `forgot` kedua untuk rin langsung menjawab 204, tanpa mail kedua (aturan 60 detik).
    - `reset` dengan kode salah menjawab `400 invalid_code`, dan password pendek menjawab `400 weak_password`.
    - `reset` dengan kode benar menjawab 200 dengan `token`. Token register lama di `/me` menjawab 401, token baru 200. Login dengan password baru 200, password lama 401.
    - kode yang sama dipakai lagi menjawab `400 invalid_code`.
  - `TestPasswordResetLockout`: setelah `forgot`, 5 kali kode salah, lalu kode benar tetap `400 invalid_code`.
- [ ] **Step 2:** Jalankan `go test ./...`. Harus FAIL (route dan fungsinya belum ada).
- [ ] **Step 3:** Implementasi sesuai Interfaces dan Handler di atas.
- [ ] **Step 4:** Jalankan `go vet ./... && go test ./...`. Harus PASS.

### Task 3: Hapus akun

**Files:**
- Modify: `internal/httpapi/auth_handlers.go` (handler `deleteMe`), `server.go` (route `DELETE /me`)
- Test: `internal/httpapi/server_test.go`

- [ ] **Step 1: Tes gagal.** `TestDeleteAccount`: register, push 1 bookmark lewat SQL langsung (`INSERT INTO user_bookmarks … user_id = <id>`). `DELETE /me` menjawab 204. Setelah itu `/me` dengan token yang sama menjawab 401, `SELECT count(*) FROM user_bookmarks` = 0, `SELECT count(*) FROM users` = 0. `DELETE /me` tanpa token menjawab 401.
- [ ] **Step 2:** Jalankan `go test ./...`. Harus FAIL (route belum ada, 405).
- [ ] **Step 3:** Implementasi `DELETE FROM users WHERE id = $1`, lalu jawab `204`.
- [ ] **Step 4:** Jalankan `go test ./...`. Harus PASS.

### Task 4: Sync push/pull

**Files:**
- Create: `internal/httpapi/sync.go`
- Modify: `internal/httpapi/json.go` (`readJSONMax(w, r, v, max int64) error`, `readJSON` memanggilnya dengan `maxBodyBytes`), `server.go` (route `POST /sync/{table}`, `GET /sync/{table}`)
- Test: `internal/httpapi/sync_test.go`

**Interfaces:**
- `var syncTables = map[string]syncTable{…}` dengan `type syncTable struct{ push string; order string }`. `push` berisi SQL dengan `$1` = user id (uuid) dan `$2` = rows (jsonb). Disalin dari `Previous-app/supabase/migrations/20261010000124_sync_push_rpcs.sql`: badan `INSERT … ON CONFLICT … WHERE` per fungsi, dengan `(select auth.uid())` diganti `$1::uuid`, `rows` diganti `$2::jsonb`, dan `public.lesson_status_rank(x)` di-inline jadi `CASE x WHEN 'done' THEN 2 WHEN 'in_progress' THEN 1 ELSE 0 END`. `order` (tie-break pull) per tabel: bookmarks/srs_cards/lesson_progress/review_logs/exercise_attempts/game_scores/streak_freezes = `id`; settings = `key`; daily_stats = `date, device_id`.
- Push: decode `struct{ Rows json.RawMessage \`json:"rows"\` }` lewat `readJSONMax(…, 4<<20)`. `Exec` menghasilkan `RowsAffected` → `200 {"count": n}`. `database.IsInvalidData(err)` → `400 invalid_rows`. Tabel tidak dikenal → `404 unknown_table`. Tidak ada token → `401`.
- Pull: `SELECT coalesce(json_agg(t ORDER BY t.updated_at, <order dengan prefix t.>), '[]') FROM (SELECT * FROM <table> WHERE user_id = $1 AND ($2::timestamptz IS NULL OR updated_at > $2) ORDER BY updated_at, <order> OFFSET $3 LIMIT $4) t`. Nama tabel hanya diambil dari key `syncTables`. `since` kosong dikirim sebagai `nil`, lainnya diteruskan apa adanya (Postgres yang mem-parse; `IsInvalidData` → `400 bad_request`). `offset` (default 0, harus ≥ 0) dan `limit` (default 1000, 1–1000; di atas 1000 dibatasi ke 1000) di-parse dengan `strconv.Atoi`; gagal → `400 bad_request`. Tulis hasilnya sebagai bytes JSON mentah dengan `Content-Type: application/json`.

- [ ] **Step 1: Tes gagal** (`sync_test.go`, pakai `newTestServer`, dua user A dan B):
  - `TestSyncBookmarksLWW`: A push 1 bookmark (`client_updated_at` T1) → `count 1`. Push versi `label_snapshot` baru dengan T0 < T1 → `count 0`. Push dengan T2 > T1 → `count 1`. Pull tanpa `since` mengembalikan 1 baris dengan label T2 dan `user_id` = id A.
  - `TestSyncSrsRepsWins`: kartu `reps 5` lalu push `reps 3` dengan `client_updated_at` lebih baru → `count 0`, dan pull tetap `reps 5`.
  - `TestSyncLessonStatus`: `done` lalu `in_progress` yang lebih baru → `count 0`.
  - `TestSyncAppendOnly`: push review log yang sama 2 kali → `count 1`, lalu `count 0`.
  - `TestSyncIsolation`: B push bookmark dengan field `"user_id": <id A>` di dalam baris → `count 1`. Pull oleh A → `[]`, pull oleh B → 1 baris dengan `user_id` = id B.
  - `TestSyncSince`: A push 2 bookmark. Pull pertama mengembalikan 2 baris. Pull dengan `since` = `updated_at` baris terakhir (string persis dari respons) → `[]`. `since=bukan-tanggal` → 400.
  - `TestSyncBadInput`: `rows: {}` (bukan array) → `400 invalid_rows`. `card_type: "nope"` → `400 invalid_rows`. `client_updated_at` 2 hari ke depan → `400 invalid_rows`. `rows: []` → `200 count 0`. `/sync/users` → `404 unknown_table`. Tanpa token → 401. `limit=0` → 400.
  - `TestSyncAllTablesRoundTrip`: untuk setiap key di `syncTables`, push 1 baris minimal yang valid → `count 1`, dan pull → 1 baris. Ini memastikan ke-9 SQL yang disalin benar-benar jalan.
- [ ] **Step 2:** Jalankan `go test ./...`. Harus FAIL.
- [ ] **Step 3:** Implementasi sesuai Interfaces.
- [ ] **Step 4:** Jalankan `go vet ./... && go test ./...`. Harus PASS.

### Task 5: Purge harian dan deploy

**Files:**
- Modify: `cmd/api/main.go`

- [ ] **Step 1:** Di `main`, setelah `database.Open`, jalankan goroutine: `Purge` sekali, lalu `time.NewTicker(24*time.Hour)`. Error dicatat di log, tidak fatal. Pasang mailer dengan `mail.NewSMTP(cfg…)`.
- [ ] **Step 2:** Jalankan `go vet ./... && go build ./...` dan seluruh tes. Harus PASS. Rebuild API dev (`up -d --build`), lalu cek `forgot`. Kode resetnya muncul di `docker compose … logs api`, karena SMTP dev kosong. Dev stack tetap dibiarkan jalan.
- [ ] **Step 3 (butuh user):** User mengisi `SMTP_USER`, `SMTP_PASS`, `MAIL_FROM` di `~/apps/kotobana/.env.production`, dan memverifikasi domain pengirim di Brevo.
- [ ] **Step 4:** Deploy ke VPS (sebagai deploy-daniel): upload kode ke `~/apps/kotobana` (tanpa `.env.production`, `*.exe`, `*.db`, `docs/`). Pastikan tabelnya masih kosong, lalu `docker exec kotobana-db-1 psql -U kotobana -d kotobana -c 'DROP TABLE sessions, users'`. Setelah itu `docker compose -f compose.prod.yml --env-file .env.production up -d --build`.
- [ ] **Step 5:** Verifikasi di `https://kotobana-api.studiodesign.live`: `/health` 200. Register akun tes → `id` berupa UUID. `forgot` ke email nyata milik user → email Brevo masuk. `DELETE /me` akun tes → 204.
