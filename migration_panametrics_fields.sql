-- MAQ CRM: Panametrics tracker fields on opportunities (Industry, Category, Latest update).
-- "latest_update" is exported in red after the notes on the Panametrics tracker sheet. Safe to re-run.
alter table opportunities add column if not exists industry text;
alter table opportunities add column if not exists category text;
alter table opportunities add column if not exists latest_update text;
-- purchase_price: what MAQ pays Panametrics for a local (PKR) order. The tracker shows this instead of the PKR selling price.
alter table opportunities add column if not exists purchase_price numeric;

select column_name from information_schema.columns
where table_name = 'opportunities' and column_name in ('industry','category','latest_update','purchase_price') order by 1;
