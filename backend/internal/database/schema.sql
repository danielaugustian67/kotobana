-- Applied on every start, so every statement is idempotent.
-- Sync tables and their rules come from the old app's Supabase schema
-- (Previous-app/supabase/migrations), with auth.users replaced by users.
-- client_updated_at = device time of the change (conflict resolution)
-- updated_at        = server now() via trigger (pull cursor only)

-- ===== Accounts =====
create table if not exists users (
  id            uuid primary key default gen_random_uuid(),
  email         text not null unique,
  password_hash text,
  google_sub    text unique,
  created_at    timestamptz not null default now()
);

create table if not exists sessions (
  token_hash text primary key,
  user_id    uuid not null references users (id) on delete cascade,
  expires_at timestamptz not null
);
create index if not exists sessions_user_id_idx on sessions (user_id);

-- One pending password-reset code per user; only its hash is stored.
-- sends and attempts count within a 24-hour window from window_start, so asking for
-- new codes never refills the guesses and cannot flood an inbox.
create table if not exists password_resets (
  user_id      uuid primary key references users (id) on delete cascade,
  code_hash    text not null,
  created_at   timestamptz not null default now(), -- when the current code was sent
  expires_at   timestamptz not null,
  attempts     integer not null default 0,
  sends        integer not null default 1,
  window_start timestamptz not null default now()
);

-- ===== Shared trigger =====
create or replace function set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  if (to_jsonb(new) ->> 'client_updated_at')::timestamptz > now() + interval '24 hours' then
    raise exception 'client_updated_at is more than 24 hours in the future'
      using errcode = '22008';
  end if;
  return new;
end;
$$;

-- ===== Natural-key tables: PK (user_id, id) with deterministic UUIDv5 ids =====
create table if not exists user_bookmarks (
  user_id uuid not null references users (id) on delete cascade,
  id uuid not null,
  word_id integer not null,
  label_snapshot text not null check (octet_length(label_snapshot) <= 1024),
  created_at timestamptz not null,
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id),
  unique (user_id, word_id)
);

create table if not exists user_srs_cards (
  user_id uuid not null references users (id) on delete cascade,
  id uuid not null,
  card_type text not null check (card_type in (
    'word', 'kana', 'kanji', 'grammar', 'conjugation', 'hangul', 'ko_word', 'ko_grammar', 'ko_conjugation')),
  item_id text not null check (octet_length(item_id) <= 256),
  direction text not null default 'jp_to_meaning' check (octet_length(direction) <= 64),
  label_snapshot text not null check (octet_length(label_snapshot) <= 1024),
  state text not null check (state in ('new', 'learning', 'review', 'relearning')),
  due_at timestamptz,
  interval_days real not null default 0,
  ease real not null default 2.5,
  reps integer not null default 0,
  lapses integer not null default 0,
  is_orphan boolean not null default false,
  created_at timestamptz not null,
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id),
  unique (user_id, card_type, item_id, direction)
);

create table if not exists user_lesson_progress (
  user_id uuid not null references users (id) on delete cascade,
  id uuid not null,
  lesson_id text not null check (octet_length(lesson_id) <= 256),
  status text not null check (status in ('not_started', 'in_progress', 'done')),
  score real,
  completed_at timestamptz,
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id),
  unique (user_id, lesson_id)
);

create table if not exists user_settings (
  user_id uuid not null references users (id) on delete cascade,
  key text not null check (octet_length(key) <= 256),
  value jsonb check (octet_length(value::text) <= 8192),
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);

-- ===== Append-only tables (updated_at = time received by the server) =====
create table if not exists user_review_logs (
  id uuid primary key,
  user_id uuid not null references users (id) on delete cascade,
  card_id uuid not null,
  rating smallint not null check (rating between 1 and 4),
  reviewed_at timestamptz not null,
  study_date date not null,
  prev_state text check (octet_length(prev_state) <= 64),
  prev_interval real,
  new_interval real,
  duration_ms integer,
  updated_at timestamptz not null default now()
);

create table if not exists user_exercise_attempts (
  id uuid primary key,
  user_id uuid not null references users (id) on delete cascade,
  exercise_type text not null check (octet_length(exercise_type) <= 64),
  item_id text check (octet_length(item_id) <= 256),
  correct boolean not null,
  answered_at timestamptz not null,
  study_date date not null,
  duration_ms integer,
  updated_at timestamptz not null default now()
);

create table if not exists user_game_scores (
  id uuid primary key,
  user_id uuid not null references users (id) on delete cascade,
  game text not null check (octet_length(game) <= 64),
  score integer not null,
  accuracy real,
  played_at timestamptz not null,
  updated_at timestamptz not null default now()
);

create table if not exists user_streak_freezes (
  id uuid primary key,
  user_id uuid not null references users (id) on delete cascade,
  covered_date date not null,
  created_at timestamptz not null,
  updated_at timestamptz not null default now(),
  unique (user_id, covered_date)
);

-- ===== Per-device table: one writer per (date, device) =====
create table if not exists user_daily_stats (
  user_id uuid not null references users (id) on delete cascade,
  date date not null,
  device_id uuid not null,
  new_count integer not null default 0,
  review_count integer not null default 0,
  correct_count integer not null default 0,
  study_ms integer not null default 0,
  xp integer not null default 0,
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, date, device_id)
);

-- ===== updated_at triggers =====
create or replace trigger set_updated_at before insert or update on user_bookmarks
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert or update on user_srs_cards
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert or update on user_lesson_progress
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert or update on user_settings
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert or update on user_daily_stats
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert on user_review_logs
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert on user_exercise_attempts
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert on user_game_scores
  for each row execute function set_updated_at();
create or replace trigger set_updated_at before insert on user_streak_freezes
  for each row execute function set_updated_at();

-- ===== Pull-cursor indexes =====
create index if not exists user_bookmarks_pull_idx on user_bookmarks (user_id, updated_at);
create index if not exists user_srs_cards_pull_idx on user_srs_cards (user_id, updated_at);
create index if not exists user_lesson_progress_pull_idx on user_lesson_progress (user_id, updated_at);
create index if not exists user_settings_pull_idx on user_settings (user_id, updated_at);
create index if not exists user_review_logs_pull_idx on user_review_logs (user_id, updated_at);
create index if not exists user_exercise_attempts_pull_idx on user_exercise_attempts (user_id, updated_at);
create index if not exists user_game_scores_pull_idx on user_game_scores (user_id, updated_at);
create index if not exists user_streak_freezes_pull_idx on user_streak_freezes (user_id, updated_at);
create index if not exists user_daily_stats_pull_idx on user_daily_stats (user_id, updated_at);
