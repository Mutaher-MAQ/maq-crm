-- Pay orders given with a bid (bid security), kept on the RFQ so the ones still out can be followed up.
begin;
alter table opportunities add column if not exists pay_order_status text
  check (pay_order_status in ('needed','given','returned','forfeited'));
alter table opportunities add column if not exists pay_order_amount numeric;
alter table opportunities add column if not exists pay_order_number text;
alter table opportunities add column if not exists pay_order_bank text;
alter table opportunities add column if not exists pay_order_date date;
alter table opportunities add column if not exists pay_order_expiry date;
alter table opportunities add column if not exists pay_order_returned date;
commit;
