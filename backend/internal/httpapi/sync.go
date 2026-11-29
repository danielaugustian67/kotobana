package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"strings"

	"kotobana/backend/internal/database"
)

// Sync, ported from the old app's Supabase RPCs (Previous-app/supabase/migrations/20261010000124_sync_push_rpcs.sql).
// Each table's push applies its conflict rule in one statement; the owner is always $1, the session's user,
// never a value from the rows ($2). Pull pages through a user's rows by server updated_at.

const maxSyncBodyBytes = 1 << 20 // the old engine's 500-row batches are ~150-300 KB

type syncTable struct {
	push string // $1 = user id, $2 = rows (JSON array)
	pull string // $1 = user id, $2 = since (nullable), $3 = offset, $4 = limit
}

var syncTables = map[string]syncTable{
	// Bookmarks / settings / daily stats: last-write-wins on client_updated_at.
	"user_bookmarks": {pull: pullSQL("user_bookmarks", "id"), push: `
		INSERT INTO user_bookmarks AS t (user_id, id, word_id, label_snapshot, created_at, client_updated_at, deleted_at)
		SELECT $1::uuid, r.id, r.word_id, r.label_snapshot, r.created_at, r.client_updated_at, r.deleted_at
		FROM jsonb_to_recordset($2::jsonb) AS r(
		  id uuid, word_id integer, label_snapshot text, created_at timestamptz,
		  client_updated_at timestamptz, deleted_at timestamptz)
		ON CONFLICT (user_id, id) DO UPDATE SET
		  word_id = excluded.word_id,
		  label_snapshot = excluded.label_snapshot,
		  client_updated_at = excluded.client_updated_at,
		  deleted_at = excluded.deleted_at
		WHERE excluded.client_updated_at > t.client_updated_at`},

	// SRS cards: higher reps wins, then client_updated_at.
	"user_srs_cards": {pull: pullSQL("user_srs_cards", "id"), push: `
		INSERT INTO user_srs_cards AS t
		  (user_id, id, card_type, item_id, direction, label_snapshot, state, due_at,
		   interval_days, ease, reps, lapses, is_orphan, created_at, client_updated_at, deleted_at)
		SELECT $1::uuid, r.id, r.card_type, r.item_id, coalesce(r.direction, 'jp_to_meaning'), r.label_snapshot, r.state, r.due_at,
		       r.interval_days, r.ease, r.reps, r.lapses, coalesce(r.is_orphan, false), r.created_at,
		       r.client_updated_at, r.deleted_at
		FROM jsonb_to_recordset($2::jsonb) AS r(
		  id uuid, card_type text, item_id text, direction text, label_snapshot text, state text,
		  due_at timestamptz, interval_days real, ease real, reps integer, lapses integer,
		  is_orphan boolean, created_at timestamptz, client_updated_at timestamptz, deleted_at timestamptz)
		ON CONFLICT (user_id, id) DO UPDATE SET
		  item_id = excluded.item_id,
		  label_snapshot = excluded.label_snapshot,
		  state = excluded.state,
		  due_at = excluded.due_at,
		  interval_days = excluded.interval_days,
		  ease = excluded.ease,
		  reps = excluded.reps,
		  lapses = excluded.lapses,
		  is_orphan = excluded.is_orphan,
		  client_updated_at = excluded.client_updated_at,
		  deleted_at = excluded.deleted_at
		WHERE (excluded.reps, excluded.client_updated_at) > (t.reps, t.client_updated_at)`},

	// Lesson progress: most advanced status wins, then score, then client_updated_at.
	"user_lesson_progress": {pull: pullSQL("user_lesson_progress", "id"), push: `
		INSERT INTO user_lesson_progress AS t (user_id, id, lesson_id, status, score, completed_at, client_updated_at, deleted_at)
		SELECT $1::uuid, r.id, r.lesson_id, r.status, r.score, r.completed_at, r.client_updated_at, r.deleted_at
		FROM jsonb_to_recordset($2::jsonb) AS r(
		  id uuid, lesson_id text, status text, score real, completed_at timestamptz,
		  client_updated_at timestamptz, deleted_at timestamptz)
		ON CONFLICT (user_id, id) DO UPDATE SET
		  status = excluded.status,
		  score = excluded.score,
		  completed_at = excluded.completed_at,
		  client_updated_at = excluded.client_updated_at,
		  deleted_at = excluded.deleted_at
		WHERE (CASE excluded.status WHEN 'done' THEN 2 WHEN 'in_progress' THEN 1 ELSE 0 END,
		       coalesce(excluded.score, -1), excluded.client_updated_at)
		    > (CASE t.status WHEN 'done' THEN 2 WHEN 'in_progress' THEN 1 ELSE 0 END,
		       coalesce(t.score, -1), t.client_updated_at)`},

	"user_settings": {pull: pullSQL("user_settings", "key"), push: `
		INSERT INTO user_settings AS t (user_id, key, value, client_updated_at)
		SELECT $1::uuid, r.key, r.value, r.client_updated_at
		FROM jsonb_to_recordset($2::jsonb) AS r(key text, value jsonb, client_updated_at timestamptz)
		ON CONFLICT (user_id, key) DO UPDATE SET
		  value = excluded.value,
		  client_updated_at = excluded.client_updated_at
		WHERE excluded.client_updated_at > t.client_updated_at`},

	// Daily stats: one writer per (date, device), so last-write-wins never loses data.
	"user_daily_stats": {pull: pullSQL("user_daily_stats", "date", "device_id"), push: `
		INSERT INTO user_daily_stats AS t
		  (user_id, date, device_id, new_count, review_count, correct_count, study_ms, xp, client_updated_at)
		SELECT $1::uuid, r.date, r.device_id, r.new_count, r.review_count, r.correct_count,
		       r.study_ms, r.xp, r.client_updated_at
		FROM jsonb_to_recordset($2::jsonb) AS r(
		  date date, device_id uuid, new_count integer, review_count integer, correct_count integer,
		  study_ms integer, xp integer, client_updated_at timestamptz)
		ON CONFLICT (user_id, date, device_id) DO UPDATE SET
		  new_count = excluded.new_count,
		  review_count = excluded.review_count,
		  correct_count = excluded.correct_count,
		  study_ms = excluded.study_ms,
		  xp = excluded.xp,
		  client_updated_at = excluded.client_updated_at
		WHERE excluded.client_updated_at > t.client_updated_at`},

	// Append-only tables: idempotent insert, duplicates ignored.
	"user_review_logs": {pull: pullSQL("user_review_logs", "id"), push: `
		INSERT INTO user_review_logs
		  (id, user_id, card_id, rating, reviewed_at, study_date, prev_state, prev_interval, new_interval, duration_ms)
		SELECT r.id, $1::uuid, r.card_id, r.rating, r.reviewed_at, r.study_date, r.prev_state,
		       r.prev_interval, r.new_interval, r.duration_ms
		FROM jsonb_to_recordset($2::jsonb) AS r(
		  id uuid, card_id uuid, rating smallint, reviewed_at timestamptz, study_date date,
		  prev_state text, prev_interval real, new_interval real, duration_ms integer)
		ON CONFLICT DO NOTHING`},

	"user_exercise_attempts": {pull: pullSQL("user_exercise_attempts", "id"), push: `
		INSERT INTO user_exercise_attempts
		  (id, user_id, exercise_type, item_id, correct, answered_at, study_date, duration_ms)
		SELECT r.id, $1::uuid, r.exercise_type, r.item_id, r.correct, r.answered_at, r.study_date, r.duration_ms
		FROM jsonb_to_recordset($2::jsonb) AS r(
		  id uuid, exercise_type text, item_id text, correct boolean, answered_at timestamptz,
		  study_date date, duration_ms integer)
		ON CONFLICT DO NOTHING`},

	"user_game_scores": {pull: pullSQL("user_game_scores", "id"), push: `
		INSERT INTO user_game_scores (id, user_id, game, score, accuracy, played_at)
		SELECT r.id, $1::uuid, r.game, r.score, r.accuracy, r.played_at
		FROM jsonb_to_recordset($2::jsonb) AS r(id uuid, game text, score integer, accuracy real, played_at timestamptz)
		ON CONFLICT DO NOTHING`},

	"user_streak_freezes": {pull: pullSQL("user_streak_freezes", "id"), push: `
		INSERT INTO user_streak_freezes (id, user_id, covered_date, created_at)
		SELECT r.id, $1::uuid, r.covered_date, r.created_at
		FROM jsonb_to_recordset($2::jsonb) AS r(id uuid, covered_date date, created_at timestamptz)
		ON CONFLICT DO NOTHING`},
}

// pullSQL pages a user's rows of table by server updated_at; keys break ties, as in the old engine.
func pullSQL(table string, keys ...string) string {
	order := "t.updated_at, t." + strings.Join(keys, ", t.")
	return fmt.Sprintf(`SELECT coalesce(json_agg(t ORDER BY %s), '[]') FROM (
		SELECT * FROM %s t WHERE user_id = $1 AND ($2::timestamptz IS NULL OR updated_at > $2::timestamptz)
		ORDER BY %s OFFSET $3 LIMIT $4) t`, order, table, order)
}

func (s *Server) syncPush(w http.ResponseWriter, r *http.Request) {
	u, t, ok := s.syncAuth(w, r)
	if !ok {
		return
	}
	var in struct {
		Rows json.RawMessage `json:"rows"`
	}
	if readJSONMax(w, r, &in, maxSyncBodyBytes) != nil {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	var rows any // NULL when "rows" is missing: nothing to push
	if in.Rows != nil {
		rows = string(in.Rows)
	}
	res, err := s.db.Exec(t.push, u.ID, rows)
	if database.IsInvalidData(err) {
		fail(w, http.StatusBadRequest, "invalid_rows")
		return
	}
	if err != nil {
		internal(w, err)
		return
	}
	n, _ := res.RowsAffected()
	writeJSON(w, http.StatusOK, map[string]int64{"count": n})
}

func (s *Server) syncPull(w http.ResponseWriter, r *http.Request) {
	u, t, ok := s.syncAuth(w, r)
	if !ok {
		return
	}
	q := r.URL.Query()
	offset, err1 := intParam(q.Get("offset"), 0)
	limit, err2 := intParam(q.Get("limit"), 1000)
	if err1 != nil || err2 != nil || offset < 0 || limit < 1 {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	limit = min(limit, 1000)
	var since any // NULL: everything
	if v := q.Get("since"); v != "" {
		since = v
	}
	var out []byte
	err := s.db.QueryRow(t.pull, u.ID, since, offset, limit).Scan(&out)
	if database.IsInvalidData(err) {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	if err != nil {
		internal(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Write(out)
}

// syncAuth resolves the signed-in user and the {table} of the path, answering the error itself.
func (s *Server) syncAuth(w http.ResponseWriter, r *http.Request) (user, syncTable, bool) {
	u, _, ok := s.authUser(r)
	if !ok {
		fail(w, http.StatusUnauthorized, "unauthorized")
		return u, syncTable{}, false
	}
	t, ok := syncTables[r.PathValue("table")]
	if !ok {
		fail(w, http.StatusNotFound, "unknown_table")
	}
	return u, t, ok
}

func intParam(v string, def int) (int, error) {
	if v == "" {
		return def, nil
	}
	return strconv.Atoi(v)
}
