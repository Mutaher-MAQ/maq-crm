-- Opportunity Type: adds Budgetary, Field Services and Repair Services.
-- 'aftersales' stays allowed so older records keep their value.
begin;
alter table opportunities drop constraint if exists opportunities_opportunity_type_check;
alter table opportunities add constraint opportunities_opportunity_type_check
  check (opportunity_type in ('new','replacement','upgrade','aftersales','services','budgetary','field_services','repair_services'));
commit;
