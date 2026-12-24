-- Serial number (S.No) on service-principal records, matching the principal's own tracker.
-- Existing imported records take the row number kept in their notes; new ones get the next number.
-- Safe to re-run.
begin;

alter table opportunities add column if not exists tracker_no integer;

update opportunities
   set tracker_no = greatest((regexp_match(notes, 'BV tracker row ([0-9]+)'))[1]::int, 1)
 where tracker_no is null and notes ~ 'BV tracker row [0-9]+';

create or replace function opp_tracker_no() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tracker_no is null and coalesce(new.service_line, '') <> '' and new.pipeline_stage <> 'lead' then
    perform pg_advisory_xact_lock(hashtext('opp_tracker_no'));
    select coalesce(max(tracker_no), 0) + 1 into new.tracker_no from opportunities;
  end if;
  return new;
end $$;

create or replace trigger opp_tracker_no_trg before insert or update on opportunities
  for each row execute function opp_tracker_no();

commit;
