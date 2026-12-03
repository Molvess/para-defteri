-- Private ledgers only. Apply in the Supabase SQL editor as the project owner.
-- Every row is scoped to auth.uid(); public and anonymous roles receive no access.
create table if not exists public.ledger_items (
  owner_id uuid not null references auth.users(id) on delete cascade,
  remote_id text not null,
  kind text not null check (kind in ('debts', 'people')),
  payload jsonb,
  deleted boolean not null default false,
  revision bigint not null default 1 check (revision > 0),
  updated_at timestamptz not null default now(),
  primary key (owner_id, remote_id),
  check (deleted or payload is not null)
);

create table if not exists public.ledger_operations (
  owner_id uuid not null references auth.users(id) on delete cascade,
  operation_id text not null,
  remote_id text not null,
  revision bigint not null,
  applied_at timestamptz not null default now(),
  primary key (owner_id, operation_id)
);

create table if not exists public.ledger_history (
  id bigint generated always as identity primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  remote_id text not null,
  kind text not null check (kind in ('debts', 'people')),
  payload jsonb,
  deleted boolean not null,
  revision bigint not null,
  changed_at timestamptz not null default now()
);
create index if not exists ledger_history_owner_cursor on public.ledger_history(owner_id, id);
create index if not exists ledger_history_owner_item on public.ledger_history(owner_id, remote_id, id desc);

alter table public.ledger_items enable row level security;
alter table public.ledger_operations enable row level security;
alter table public.ledger_history enable row level security;

revoke all on public.ledger_items, public.ledger_operations, public.ledger_history from anon, authenticated;
grant select on public.ledger_items, public.ledger_history to authenticated;
create policy ledger_items_read on public.ledger_items for select to authenticated using (owner_id = (select auth.uid()));
create policy ledger_history_read on public.ledger_history for select to authenticated using (owner_id = (select auth.uid()));

-- A single guarded function performs compare-and-swap, idempotency and history.
create or replace function public.apply_ledger_change(
  p_operation_id text, p_remote_id text, p_kind text,
  p_payload jsonb, p_deleted boolean, p_base_revision bigint
) returns bigint
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_owner uuid := auth.uid();
  v_item public.ledger_items%rowtype;
  v_existing bigint;
  v_revision bigint;
begin
  if v_owner is null then raise exception 'Sign in required'; end if;
  if length(p_operation_id) < 8 or length(p_remote_id) < 8
      or p_kind not in ('debts', 'people') or p_base_revision < 0
      or (not p_deleted and p_payload is null) then
    raise exception 'Invalid ledger operation';
  end if;
  -- Serialize writes for one user and item, including creation races.
  perform pg_advisory_xact_lock(hashtextextended(v_owner::text || ':' || p_remote_id, 0));
  select revision into v_existing from public.ledger_operations
    where owner_id = v_owner and operation_id = p_operation_id;
  if found then return v_existing; end if;
  select * into v_item from public.ledger_items
    where owner_id = v_owner and remote_id = p_remote_id for update;
  if found then
    if v_item.kind <> p_kind then raise exception 'Kind mismatch'; end if;
    if v_item.revision <> p_base_revision then raise exception 'Revision conflict'; end if;
    v_revision := v_item.revision + 1;
    update public.ledger_items set payload = p_payload, deleted = p_deleted,
      revision = v_revision, updated_at = now()
      where owner_id = v_owner and remote_id = p_remote_id;
  else
    if p_base_revision <> 0 then raise exception 'Revision conflict'; end if;
    v_revision := 1;
    insert into public.ledger_items(owner_id, remote_id, kind, payload, deleted, revision)
      values (v_owner, p_remote_id, p_kind, p_payload, p_deleted, v_revision);
  end if;
  insert into public.ledger_history(owner_id, remote_id, kind, payload, deleted, revision)
    values (v_owner, p_remote_id, p_kind, p_payload, p_deleted, v_revision);
  insert into public.ledger_operations(owner_id, operation_id, remote_id, revision)
    values (v_owner, p_operation_id, p_remote_id, v_revision);
  return v_revision;
end;
$$;
revoke all on function public.apply_ledger_change(text,text,text,jsonb,boolean,bigint) from public, anon;
grant execute on function public.apply_ledger_change(text,text,text,jsonb,boolean,bigint) to authenticated;
