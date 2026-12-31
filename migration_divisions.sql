-- Divisions of a customer or principal, and which one a record is for.
-- A dropdown appears on the record form only when the chosen customer or principal has divisions.
-- The division lists themselves are data, set in the database, not in this file.
alter table customers add column if not exists divisions text[];
alter table principals add column if not exists divisions text[];
alter table opportunities add column if not exists customer_division text;
alter table opportunities add column if not exists principal_division text;
