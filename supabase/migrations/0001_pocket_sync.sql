-- Pocket cloud sync: one table of records, protected by Row Level Security.
-- Paste this whole file into Supabase > SQL Editor > New query, then press Run. Safe to run once.
--
-- Why one generic table instead of one table per kind of record:
--   * Pocket keeps its data in IndexedDB first. The cloud is a synchronised copy, so it only has
--     to store each record, say who changed it last, and remember deletions.
--   * Adding a field to a transaction later needs no cloud migration.
--   * It is much smaller, so there is less that can be wrong. Analytics tables for Python can be
--     built later with views over the `data` column.

create table public.records (
  user_id    uuid        not null references auth.users (id) on delete cascade,
  kind       text        not null check (kind in (
                'accounts', 'transactions', 'commitments', 'wishlistHolds', 'budgets',
                'payCycles', 'savingsGoals', 'savingsContributions', 'recurringCommitments', 'settings')),
  id         text        not null check (char_length(id) between 1 and 100),
  data       jsonb       not null default '{}'::jsonb check (pg_column_size(data) <= 20000),
  -- When the person last changed it, on their device. The newest edit wins a conflict.
  updated_at timestamptz not null,
  -- Which device made that edit. Breaks the tie if two edits have exactly the same time.
  device_id  text        not null check (char_length(device_id) between 1 and 64),
  -- A deleted record stays as a "tombstone" so the deletion reaches the other devices.
  deleted    boolean     not null default false,
  -- Ever increasing number given by the server, so a device can ask "what changed since #N?".
  seq        bigint      not null,
  primary key (user_id, kind, id)
);

create sequence public.records_seq;

create function public.records_set_seq() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.seq := nextval('public.records_seq');
  return new;
end $$;

create trigger records_set_seq
  before insert or update on public.records
  for each row execute function public.records_set_seq();

create index records_user_seq on public.records (user_id, seq);

-- Row Level Security: a signed-in person can read only their own rows, and nobody can write
-- directly. Writes go through push_records() below, which enforces the rules.
alter table public.records enable row level security;

create policy "read own records" on public.records
  for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.records from anon, authenticated;
grant select on public.records to authenticated;

-- The only way to write. Takes a JSON array of records and returns how many were accepted.
-- A record is accepted only if it is newer than the copy already stored (last edit wins), so a
-- device that was offline for a week cannot overwrite someone else's later change.
create function public.push_records(rows jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  accepted integer;
begin
  if uid is null then
    raise exception 'Not signed in' using errcode = '28000';
  end if;
  if jsonb_typeof(rows) <> 'array' or jsonb_array_length(rows) > 500 then
    raise exception 'Send an array of at most 500 records' using errcode = '22023';
  end if;

  with incoming as (
    select r.kind, r.id, r.data, r.device_id, r.deleted,
           -- A device with a wrong clock cannot win every future conflict by dating edits ahead.
           least(r.updated_at, now()) as updated_at
    from jsonb_to_recordset(rows) as r (kind text, id text, data jsonb, updated_at timestamptz,
                                        device_id text, deleted boolean)
  ), written as (
    insert into public.records as t (user_id, kind, id, data, updated_at, device_id, deleted)
    select uid, kind, id, coalesce(data, '{}'::jsonb), updated_at, device_id, coalesce(deleted, false)
    from incoming
    on conflict (user_id, kind, id) do update
      set data = excluded.data, updated_at = excluded.updated_at,
          device_id = excluded.device_id, deleted = excluded.deleted
      where (excluded.updated_at, excluded.device_id) > (t.updated_at, t.device_id)
    returning 1
  )
  select count(*) into accepted from written;
  return accepted;
end $$;

revoke all on function public.push_records(jsonb) from public, anon;
grant execute on function public.push_records(jsonb) to authenticated;
