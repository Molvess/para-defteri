-- PROPOSAL ONLY. Do not apply before the owner approves the retention policy.
-- Recovery history would be retained for 90 days and at most 1,000 revisions
-- per account. Current rows and deletion tombstones would remain for late devices.
create or replace function public.maintain_ledger_history() returns trigger
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  delete from public.ledger_history h
    where h.owner_id = new.owner_id and
      (h.changed_at < now() - interval '90 days' or h.id not in (
        select id from public.ledger_history
          where owner_id = new.owner_id order by id desc limit 1000
      ));
  update public.ledger_items
    set payload = null
    where owner_id = new.owner_id and deleted
      and updated_at < now() - interval '90 days' and payload is not null;
  return null;
end;
$$;
drop trigger if exists maintain_ledger_history_after_insert on public.ledger_history;
create trigger maintain_ledger_history_after_insert
after insert on public.ledger_history for each row
execute function public.maintain_ledger_history();
