package httpapi

import (
	"fmt"
	"net/url"
	"strings"
	"testing"
	"time"
)

type row = map[string]any

func ts(d time.Duration) string { return time.Now().Add(d).UTC().Format(time.RFC3339Nano) }

func push(call callFunc, tok, table string, want int, rows ...row) map[string]any {
	if rows == nil {
		rows = []row{}
	}
	return obj(call("POST", "/sync/"+table, tok, map[string]any{"rows": rows}, want))
}

func count(t *testing.T, out map[string]any, want float64) {
	t.Helper()
	if out["count"] != want {
		t.Fatalf("count = %v, want %v", out["count"], want)
	}
}

func pull(t *testing.T, call callFunc, tok, table, since string) []any {
	t.Helper()
	path := "/sync/" + table
	if since != "" {
		path += "?since=" + url.QueryEscape(since)
	}
	rows, ok := call("GET", path, tok, nil, 200).([]any)
	if !ok {
		t.Fatalf("pull %s did not answer a JSON array", table)
	}
	return rows
}

const (
	uuid1 = "6f1c1e0a-0b6e-5c4b-9a51-0d6c5b9d2a01"
	uuid2 = "6f1c1e0a-0b6e-5c4b-9a51-0d6c5b9d2a02"
)

func bookmark(id string, word int, label, at string) row {
	return row{"id": id, "word_id": word, "label_snapshot": label, "created_at": at, "client_updated_at": at}
}

func srsCard(reps int, at string) row {
	return row{"id": uuid1, "card_type": "word", "item_id": "42", "label_snapshot": "猫", "state": "review",
		"reps": reps, "lapses": 0, "interval_days": 3, "ease": 2.5, "created_at": at, "client_updated_at": at}
}

func TestSyncBookmarksLWW(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, id := register(call, "rin@example.com")
	count(t, push(call, tok, "user_bookmarks", 200, bookmark(uuid1, 1, "t1", ts(-time.Hour))), 1)
	count(t, push(call, tok, "user_bookmarks", 200, bookmark(uuid1, 1, "t0", ts(-2*time.Hour))), 0)
	count(t, push(call, tok, "user_bookmarks", 200, bookmark(uuid1, 1, "t2", ts(0))), 1)
	rows := pull(t, call, tok, "user_bookmarks", "")
	if len(rows) != 1 || obj(rows[0])["label_snapshot"] != "t2" || obj(rows[0])["user_id"] != id {
		t.Fatalf("pull = %v", rows)
	}
}

func TestSyncSrsRepsWins(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	count(t, push(call, tok, "user_srs_cards", 200, srsCard(5, ts(-time.Hour))), 1)
	count(t, push(call, tok, "user_srs_cards", 200, srsCard(3, ts(0))), 0)
	if rows := pull(t, call, tok, "user_srs_cards", ""); len(rows) != 1 || obj(rows[0])["reps"] != float64(5) {
		t.Fatalf("pull = %v", rows)
	}
}

func TestSyncLessonStatus(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	lesson := func(status, at string) row {
		return row{"id": uuid1, "lesson_id": "n5-01", "status": status, "client_updated_at": at}
	}
	count(t, push(call, tok, "user_lesson_progress", 200, lesson("done", ts(-time.Hour))), 1)
	count(t, push(call, tok, "user_lesson_progress", 200, lesson("in_progress", ts(0))), 0)
}

func TestSyncAppendOnly(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	log := row{"id": uuid1, "card_id": uuid2, "rating": 3, "reviewed_at": ts(0), "study_date": "2026-11-21"}
	count(t, push(call, tok, "user_review_logs", 200, log), 1)
	count(t, push(call, tok, "user_review_logs", 200, log), 0)
}

func TestSyncIsolation(t *testing.T) {
	_, call, _ := newTestServer(t)
	tokA, idA := register(call, "rin@example.com")
	tokB, idB := register(call, "aoi@example.com")
	b := bookmark(uuid1, 1, "mine", ts(0))
	b["user_id"] = idA // ignored: the owner always comes from the session
	count(t, push(call, tokB, "user_bookmarks", 200, b), 1)
	if rows := pull(t, call, tokA, "user_bookmarks", ""); len(rows) != 0 {
		t.Fatalf("A sees B's rows: %v", rows)
	}
	if rows := pull(t, call, tokB, "user_bookmarks", ""); len(rows) != 1 || obj(rows[0])["user_id"] != idB {
		t.Fatalf("B pull = %v", rows)
	}
}

func TestSyncSince(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	count(t, push(call, tok, "user_bookmarks", 200, bookmark(uuid1, 1, "a", ts(0)), bookmark(uuid2, 2, "b", ts(0))), 2)
	rows := pull(t, call, tok, "user_bookmarks", "")
	if len(rows) != 2 {
		t.Fatalf("first pull = %v", rows)
	}
	last := obj(rows[1])["updated_at"].(string)
	if again := pull(t, call, tok, "user_bookmarks", last); len(again) != 0 {
		t.Fatalf("pull since %s = %v, want none", last, again)
	}
	call("GET", "/sync/user_bookmarks?since=bukan-tanggal", tok, nil, 400)
}

func TestSyncBadInput(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	invalid := func(body any) {
		t.Helper()
		if e := obj(call("POST", "/sync/user_srs_cards", tok, body, 400))["error"]; e != "invalid_rows" {
			t.Fatalf("error = %v, want invalid_rows", e)
		}
	}
	invalid(map[string]any{"rows": map[string]any{}})
	bad := srsCard(1, ts(0))
	bad["card_type"] = "nope"
	invalid(map[string]any{"rows": []row{bad}})
	future := srsCard(1, ts(48*time.Hour))
	invalid(map[string]any{"rows": []row{future}})
	wrongType := srsCard(1, ts(0))
	wrongType["reps"] = "many"
	invalid(map[string]any{"rows": []row{wrongType}})

	count(t, push(call, tok, "user_srs_cards", 200), 0)
	call("POST", "/sync/users", tok, map[string]any{"rows": []row{}}, 404)
	call("GET", "/sync/users", tok, nil, 404)
	call("POST", "/sync/user_srs_cards", "", map[string]any{"rows": []row{}}, 401)
	call("GET", "/sync/user_srs_cards", "", nil, 401)
	call("GET", "/sync/user_srs_cards?limit=0", tok, nil, 400)
	call("GET", "/sync/user_srs_cards?offset=-1", tok, nil, 400)
	call("GET", "/sync/user_srs_cards?limit=5000", tok, nil, 200)
}

func TestSyncAllTablesRoundTrip(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	now := ts(0)
	samples := map[string]row{
		"user_bookmarks":       bookmark(uuid1, 1, "猫", now),
		"user_srs_cards":       srsCard(1, now),
		"user_lesson_progress": {"id": uuid1, "lesson_id": "n5-01", "status": "done", "score": 0.9, "completed_at": now, "client_updated_at": now},
		"user_settings":        {"key": "daily_goal", "value": map[string]any{"new": 10}, "client_updated_at": now},
		"user_daily_stats": {"date": "2026-11-21", "device_id": uuid2, "new_count": 3, "review_count": 10,
			"correct_count": 8, "study_ms": 60000, "xp": 30, "client_updated_at": now},
		"user_review_logs":       {"id": uuid1, "card_id": uuid2, "rating": 4, "reviewed_at": now, "study_date": "2026-11-21"},
		"user_exercise_attempts": {"id": uuid1, "exercise_type": "kana_quiz", "item_id": "a", "correct": true, "answered_at": now, "study_date": "2026-11-21"},
		"user_game_scores":       {"id": uuid1, "game": "speed_drill", "score": 120, "accuracy": 0.95, "played_at": now},
		"user_streak_freezes":    {"id": uuid1, "covered_date": "2026-11-20", "created_at": now},
	}
	if len(samples) != len(syncTables) {
		t.Fatalf("%d samples for %d sync tables", len(samples), len(syncTables))
	}
	for table, r := range samples {
		count(t, push(call, tok, table, 200, r), 1)
		if rows := pull(t, call, tok, table, ""); len(rows) != 1 {
			t.Fatalf("%s pull = %v", table, rows)
		}
	}
}

// Size caps keep one account from exhausting the 128 MB API container or the shared database.
func TestSyncSizeLimits(t *testing.T) {
	_, call, _ := newTestServer(t)
	tok, _ := register(call, "rin@example.com")
	big := bookmark(uuid1, 1, strings.Repeat("あ", 1000), ts(0)) // 3000 bytes
	if e := push(call, tok, "user_bookmarks", 400, big)["error"]; e != "invalid_rows" {
		t.Fatalf("oversized label error = %v", e)
	}
	setting := row{"key": "notes", "value": strings.Repeat("x", 9000), "client_updated_at": ts(0)}
	if e := push(call, tok, "user_settings", 400, setting)["error"]; e != "invalid_rows" {
		t.Fatalf("oversized setting error = %v", e)
	}
	var rows []row
	for i := range 2000 { // ~1.4 MB, over the 1 MB push limit
		rows = append(rows, row{"key": fmt.Sprintf("k%04d", i), "value": strings.Repeat("v", 600), "client_updated_at": ts(0)})
	}
	push(call, tok, "user_settings", 400, rows...)
}
