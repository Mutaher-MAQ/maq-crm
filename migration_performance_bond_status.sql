-- A status for the performance bond, so one that still has to be given with an order is flagged.
begin;
alter table opportunities add column if not exists perf_bond_status text
  check (perf_bond_status in ('needed','given','returned','forfeited'));
update opportunities set perf_bond_status = case when perf_bond_returned is null then 'given' else 'returned' end
  where perf_bond_status is null and (perf_bond_number is not null or perf_bond_amount is not null or perf_bond_bank is not null);
commit;
