-- Performance bond given with an order. It stays "out" until a returned date is entered.
begin;
alter table opportunities add column if not exists perf_bond_number text;
alter table opportunities add column if not exists perf_bond_bank text;
alter table opportunities add column if not exists perf_bond_amount numeric;
alter table opportunities add column if not exists perf_bond_expiry date;
alter table opportunities add column if not exists perf_bond_returned date;
commit;
