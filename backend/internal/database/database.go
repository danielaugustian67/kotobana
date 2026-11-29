// Package database opens the PostgreSQL connection and owns the schema.
package database

import (
	"database/sql"
	_ "embed"
	"errors"

	"github.com/jackc/pgx/v5/pgconn"
	_ "github.com/jackc/pgx/v5/stdlib"
)

//go:embed schema.sql
var schema string

// Open connects to PostgreSQL and makes sure the schema exists.
func Open(dsn string) (*sql.DB, error) {
	db, err := sql.Open("pgx", dsn)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(10)
	// ponytail: schema applied on start; switch to versioned migrations when tables start changing.
	if _, err = db.Exec(schema); err != nil {
		db.Close()
		return nil, err
	}
	return db, nil
}

// Purge removes sync tombstones older than 30 days (other devices have pulled them by then),
// plus expired sessions and password-reset rows whose code and 24-hour window are both over.
func Purge(db *sql.DB) error {
	_, err := db.Exec(`
		DELETE FROM user_bookmarks WHERE deleted_at < now() - interval '30 days';
		DELETE FROM user_srs_cards WHERE deleted_at < now() - interval '30 days';
		DELETE FROM user_lesson_progress WHERE deleted_at < now() - interval '30 days';
		DELETE FROM sessions WHERE expires_at < now();
		DELETE FROM password_resets WHERE window_start < now() - interval '24 hours' AND expires_at < now();`)
	return err
}

// IsUniqueViolation reports whether err is a PostgreSQL unique_violation.
func IsUniqueViolation(err error) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && pg.Code == "23505"
}

// IsInvalidData reports whether err is the client's fault: bad data (SQLSTATE class 22)
// or a broken constraint (class 23).
func IsInvalidData(err error) bool {
	var pg *pgconn.PgError
	return errors.As(err, &pg) && len(pg.Code) == 5 && (pg.Code[:2] == "22" || pg.Code[:2] == "23")
}
