-- Notes written while studying: one per topic (a lesson id, 'kanji-<kanji>', or 'general'), last edit wins.
-- Same shape and rules as user_bookmarks in 20261129000000_sync_schema.sql.

create table if not exists public.user_notes (
  user_id uuid not null references auth.users (id) on delete cascade,
  id uuid not null,
  topic text not null check (octet_length(topic) <= 256),
  title text not null check (octet_length(title) <= 256),
  body text not null check (octet_length(body) <= 40000),
  created_at timestamptz not null,
  client_updated_at timestamptz not null,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id),
  unique (user_id, topic)
);

create or replace trigger set_updated_at before insert or update on public.user_notes
  for each row execute function public.set_updated_at();

create index if not exists user_notes_pull_idx on public.user_notes (user_id, updated_at);

-- Signed-in users, own rows only; no DELETE (soft delete via deleted_at, purged below).
alter table public.user_notes enable row level security;
create policy "own select" on public.user_notes for select to authenticated using ((select auth.uid()) = user_id);
create policy "own insert" on public.user_notes for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own update" on public.user_notes for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
grant select, insert, update on public.user_notes to authenticated;

-- SECURITY INVOKER so RLS still applies; user_id always comes from the session, never from the rows.
create or replace function public.sync_push_user_notes(rows jsonb)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare n integer;
begin
  INSERT INTO public.user_notes AS t (user_id, id, topic, title, body, created_at, client_updated_at, deleted_at)
  SELECT (select auth.uid()), r.id, r.topic, r.title, r.body, r.created_at, r.client_updated_at, r.deleted_at
  FROM jsonb_to_recordset(rows) AS r(
    id uuid, topic text, title text, body text, created_at timestamptz,
    client_updated_at timestamptz, deleted_at timestamptz)
  ON CONFLICT (user_id, id) DO UPDATE SET
    title = excluded.title,
    body = excluded.body,
    client_updated_at = excluded.client_updated_at,
    deleted_at = excluded.deleted_at
  WHERE excluded.client_updated_at > t.client_updated_at;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function public.sync_push_user_notes(jsonb) from public, anon;
grant execute on function public.sync_push_user_notes(jsonb) to authenticated;

-- The daily purge also drops notes deleted more than 30 days ago.
create or replace function public.purge_deleted_rows()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.user_bookmarks where deleted_at < now() - interval '30 days';
  delete from public.user_srs_cards where deleted_at < now() - interval '30 days';
  delete from public.user_lesson_progress where deleted_at < now() - interval '30 days';
  delete from public.user_notes where deleted_at < now() - interval '30 days';
$$;
revoke execute on function public.purge_deleted_rows() from public, anon, authenticated;
