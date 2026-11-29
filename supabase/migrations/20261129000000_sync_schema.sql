-- Kotobana sync schema on Supabase, ported from the Go backend (backend/internal/database/schema.sql and
-- backend/internal/httpapi/sync.go). Supabase Auth replaces the users/sessions/password_resets tables.
-- client_updated_at = device time of the change (conflict resolution)
-- updated_at        = server now() via trigger (pull cursor only)

-- ===== Shared trigger =====
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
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
create table if not exists public.user_bookmarks (
  user_id uuid not null references auth.users (id) on delete cascade,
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

create table if not exists public.user_srs_cards (
  user_id uuid not null references auth.users (id) on delete cascade,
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

create table if not exists public.user_lesson_progress (
  user_id uuid not null references auth.users (id) on delete cascade,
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

create table if not exists public.user_settings (
  user_id uuid not null references auth.users (id) on delete cascade,
  key text not null check (octet_length(key) <= 256),
  value jsonb check (octet_length(value::text) <= 8192),
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);

-- ===== Append-only tables (updated_at = time received by the server) =====
create table if not exists public.user_review_logs (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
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

create table if not exists public.user_exercise_attempts (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  exercise_type text not null check (octet_length(exercise_type) <= 64),
  item_id text check (octet_length(item_id) <= 256),
  correct boolean not null,
  answered_at timestamptz not null,
  study_date date not null,
  duration_ms integer,
  updated_at timestamptz not null default now()
);

create table if not exists public.user_game_scores (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  game text not null check (octet_length(game) <= 64),
  score integer not null,
  accuracy real,
  played_at timestamptz not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.user_streak_freezes (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  covered_date date not null,
  created_at timestamptz not null,
  updated_at timestamptz not null default now(),
  unique (user_id, covered_date)
);

-- ===== Per-device table: one writer per (date, device) =====
create table if not exists public.user_daily_stats (
  user_id uuid not null references auth.users (id) on delete cascade,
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
create or replace trigger set_updated_at before insert or update on public.user_bookmarks
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert or update on public.user_srs_cards
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert or update on public.user_lesson_progress
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert or update on public.user_settings
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert or update on public.user_daily_stats
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert on public.user_review_logs
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert on public.user_exercise_attempts
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert on public.user_game_scores
  for each row execute function public.set_updated_at();
create or replace trigger set_updated_at before insert on public.user_streak_freezes
  for each row execute function public.set_updated_at();

-- ===== Pull-cursor indexes =====
create index if not exists user_bookmarks_pull_idx on public.user_bookmarks (user_id, updated_at);
create index if not exists user_srs_cards_pull_idx on public.user_srs_cards (user_id, updated_at);
create index if not exists user_lesson_progress_pull_idx on public.user_lesson_progress (user_id, updated_at);
create index if not exists user_settings_pull_idx on public.user_settings (user_id, updated_at);
create index if not exists user_review_logs_pull_idx on public.user_review_logs (user_id, updated_at);
create index if not exists user_exercise_attempts_pull_idx on public.user_exercise_attempts (user_id, updated_at);
create index if not exists user_game_scores_pull_idx on public.user_game_scores (user_id, updated_at);
create index if not exists user_streak_freezes_pull_idx on public.user_streak_freezes (user_id, updated_at);
create index if not exists user_daily_stats_pull_idx on public.user_daily_stats (user_id, updated_at);

-- Trigger-only function.
revoke execute on function public.set_updated_at() from public, anon, authenticated;

-- ===== Row Level Security: signed-in users, own rows only =====
-- No DELETE: deletion is a soft delete (deleted_at); tombstones are purged below.
alter table public.user_bookmarks enable row level security;
create policy "own select" on public.user_bookmarks for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_bookmarks for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own update" on public.user_bookmarks for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update on public.user_bookmarks to authenticated;

alter table public.user_srs_cards enable row level security;
create policy "own select" on public.user_srs_cards for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_srs_cards for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own update" on public.user_srs_cards for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update on public.user_srs_cards to authenticated;

alter table public.user_lesson_progress enable row level security;
create policy "own select" on public.user_lesson_progress for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_lesson_progress for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own update" on public.user_lesson_progress for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update on public.user_lesson_progress to authenticated;

alter table public.user_settings enable row level security;
create policy "own select" on public.user_settings for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_settings for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own update" on public.user_settings for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update on public.user_settings to authenticated;

alter table public.user_daily_stats enable row level security;
create policy "own select" on public.user_daily_stats for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_daily_stats for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own update" on public.user_daily_stats for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update on public.user_daily_stats to authenticated;

alter table public.user_review_logs enable row level security;
create policy "own select" on public.user_review_logs for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_review_logs for insert to authenticated with check ((select auth.uid()) = user_id);
grant select, insert on public.user_review_logs to authenticated;

alter table public.user_exercise_attempts enable row level security;
create policy "own select" on public.user_exercise_attempts for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_exercise_attempts for insert to authenticated with check ((select auth.uid()) = user_id);
grant select, insert on public.user_exercise_attempts to authenticated;

alter table public.user_game_scores enable row level security;
create policy "own select" on public.user_game_scores for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_game_scores for insert to authenticated with check ((select auth.uid()) = user_id);
grant select, insert on public.user_game_scores to authenticated;

alter table public.user_streak_freezes enable row level security;
create policy "own select" on public.user_streak_freezes for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_streak_freezes for insert to authenticated with check ((select auth.uid()) = user_id);
grant select, insert on public.user_streak_freezes to authenticated;

-- ===== Push RPCs: one per table, each applies its conflict rule in one statement =====
-- SECURITY INVOKER so RLS still applies; user_id always comes from the session, never from the rows.
-- Each returns the number of rows inserted or updated.

create or replace function public.sync_push_user_bookmarks(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_bookmarks AS t (user_id, id, word_id, label_snapshot, created_at, client_updated_at, deleted_at)
  SELECT (select auth.uid()), r.id, r.word_id, r.label_snapshot, r.created_at, r.client_updated_at, r.deleted_at
  FROM jsonb_to_recordset(rows) AS r(
    id uuid, word_id integer, label_snapshot text, created_at timestamptz,
    client_updated_at timestamptz, deleted_at timestamptz)
  ON CONFLICT (user_id, id) DO UPDATE SET
    word_id = excluded.word_id,
    label_snapshot = excluded.label_snapshot,
    client_updated_at = excluded.client_updated_at,
    deleted_at = excluded.deleted_at
  WHERE excluded.client_updated_at > t.client_updated_at;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_bookmarks(jsonb) from public, anon;
grant execute on function public.sync_push_user_bookmarks(jsonb) to authenticated;

create or replace function public.sync_push_user_srs_cards(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_srs_cards AS t
    (user_id, id, card_type, item_id, direction, label_snapshot, state, due_at,
     interval_days, ease, reps, lapses, is_orphan, created_at, client_updated_at, deleted_at)
  SELECT (select auth.uid()), r.id, r.card_type, r.item_id, coalesce(r.direction, 'jp_to_meaning'), r.label_snapshot, r.state, r.due_at,
         r.interval_days, r.ease, r.reps, r.lapses, coalesce(r.is_orphan, false), r.created_at,
         r.client_updated_at, r.deleted_at
  FROM jsonb_to_recordset(rows) AS r(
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
  WHERE (excluded.reps, excluded.client_updated_at) > (t.reps, t.client_updated_at);
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_srs_cards(jsonb) from public, anon;
grant execute on function public.sync_push_user_srs_cards(jsonb) to authenticated;

create or replace function public.sync_push_user_lesson_progress(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_lesson_progress AS t (user_id, id, lesson_id, status, score, completed_at, client_updated_at, deleted_at)
  SELECT (select auth.uid()), r.id, r.lesson_id, r.status, r.score, r.completed_at, r.client_updated_at, r.deleted_at
  FROM jsonb_to_recordset(rows) AS r(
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
         coalesce(t.score, -1), t.client_updated_at);
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_lesson_progress(jsonb) from public, anon;
grant execute on function public.sync_push_user_lesson_progress(jsonb) to authenticated;

create or replace function public.sync_push_user_settings(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_settings AS t (user_id, key, value, client_updated_at)
  SELECT (select auth.uid()), r.key, r.value, r.client_updated_at
  FROM jsonb_to_recordset(rows) AS r(key text, value jsonb, client_updated_at timestamptz)
  ON CONFLICT (user_id, key) DO UPDATE SET
    value = excluded.value,
    client_updated_at = excluded.client_updated_at
  WHERE excluded.client_updated_at > t.client_updated_at;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_settings(jsonb) from public, anon;
grant execute on function public.sync_push_user_settings(jsonb) to authenticated;

create or replace function public.sync_push_user_daily_stats(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_daily_stats AS t
    (user_id, date, device_id, new_count, review_count, correct_count, study_ms, xp, client_updated_at)
  SELECT (select auth.uid()), r.date, r.device_id, r.new_count, r.review_count, r.correct_count,
         r.study_ms, r.xp, r.client_updated_at
  FROM jsonb_to_recordset(rows) AS r(
    date date, device_id uuid, new_count integer, review_count integer, correct_count integer,
    study_ms integer, xp integer, client_updated_at timestamptz)
  ON CONFLICT (user_id, date, device_id) DO UPDATE SET
    new_count = excluded.new_count,
    review_count = excluded.review_count,
    correct_count = excluded.correct_count,
    study_ms = excluded.study_ms,
    xp = excluded.xp,
    client_updated_at = excluded.client_updated_at
  WHERE excluded.client_updated_at > t.client_updated_at;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_daily_stats(jsonb) from public, anon;
grant execute on function public.sync_push_user_daily_stats(jsonb) to authenticated;

create or replace function public.sync_push_user_review_logs(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_review_logs
    (id, user_id, card_id, rating, reviewed_at, study_date, prev_state, prev_interval, new_interval, duration_ms)
  SELECT r.id, (select auth.uid()), r.card_id, r.rating, r.reviewed_at, r.study_date, r.prev_state,
         r.prev_interval, r.new_interval, r.duration_ms
  FROM jsonb_to_recordset(rows) AS r(
    id uuid, card_id uuid, rating smallint, reviewed_at timestamptz, study_date date,
    prev_state text, prev_interval real, new_interval real, duration_ms integer)
  ON CONFLICT DO NOTHING;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_review_logs(jsonb) from public, anon;
grant execute on function public.sync_push_user_review_logs(jsonb) to authenticated;

create or replace function public.sync_push_user_exercise_attempts(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_exercise_attempts
    (id, user_id, exercise_type, item_id, correct, answered_at, study_date, duration_ms)
  SELECT r.id, (select auth.uid()), r.exercise_type, r.item_id, r.correct, r.answered_at, r.study_date, r.duration_ms
  FROM jsonb_to_recordset(rows) AS r(
    id uuid, exercise_type text, item_id text, correct boolean, answered_at timestamptz,
    study_date date, duration_ms integer)
  ON CONFLICT DO NOTHING;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_exercise_attempts(jsonb) from public, anon;
grant execute on function public.sync_push_user_exercise_attempts(jsonb) to authenticated;

create or replace function public.sync_push_user_game_scores(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_game_scores (id, user_id, game, score, accuracy, played_at)
  SELECT r.id, (select auth.uid()), r.game, r.score, r.accuracy, r.played_at
  FROM jsonb_to_recordset(rows) AS r(id uuid, game text, score integer, accuracy real, played_at timestamptz)
  ON CONFLICT DO NOTHING;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_game_scores(jsonb) from public, anon;
grant execute on function public.sync_push_user_game_scores(jsonb) to authenticated;

create or replace function public.sync_push_user_streak_freezes(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_streak_freezes (id, user_id, covered_date, created_at)
  SELECT r.id, (select auth.uid()), r.covered_date, r.created_at
  FROM jsonb_to_recordset(rows) AS r(id uuid, covered_date date, created_at timestamptz)
  ON CONFLICT DO NOTHING;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_streak_freezes(jsonb) from public, anon;
grant execute on function public.sync_push_user_streak_freezes(jsonb) to authenticated;

-- ===== Daily purge of soft-deleted rows after 30 days =====
create extension if not exists pg_cron;

create or replace function public.purge_deleted_rows()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.user_bookmarks where deleted_at < now() - interval '30 days';
  delete from public.user_srs_cards where deleted_at < now() - interval '30 days';
  delete from public.user_lesson_progress where deleted_at < now() - interval '30 days';
$$;
revoke execute on function public.purge_deleted_rows() from public, anon, authenticated;

-- 03:17 UTC, off the hour to avoid the shared cron rush.
select cron.unschedule(jobid) from cron.job where jobname = 'purge-deleted-rows';
select cron.schedule('purge-deleted-rows', '17 3 * * *', 'select public.purge_deleted_rows()');

-- ===== Keep-alive =====
-- A free project pauses after a week without outside requests (pg_cron does not count). An outside daily
-- request keeps it awake:  GET {SUPABASE_URL}/rest/v1/rpc/ping  with header  apikey: <publishable key>
create or replace function public.ping()
returns timestamptz
language sql
stable
security invoker
set search_path = ''
as $$
  select now();
$$;
revoke execute on function public.ping() from public;
grant execute on function public.ping() to anon, authenticated;
