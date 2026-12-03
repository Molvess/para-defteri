-- Read the change cursor before current rows. Concurrent writes after the
-- cursor are replayed by the client; a single snapshot remains safe to merge.
create or replace function public.get_ledger_snapshot() returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_owner uuid := auth.uid();
  v_cursor bigint;
  v_items jsonb;
begin
  if v_owner is null then raise exception 'Sign in required'; end if;
  select coalesce(max(id), 0) into v_cursor
    from public.ledger_history where owner_id = v_owner;
  select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) into v_items
    from public.ledger_items i where i.owner_id = v_owner;
  return jsonb_build_object('cursor', v_cursor, 'items', v_items);
end;
$$;
revoke all on function public.get_ledger_snapshot() from public, anon;
grant execute on function public.get_ledger_snapshot() to authenticated;
