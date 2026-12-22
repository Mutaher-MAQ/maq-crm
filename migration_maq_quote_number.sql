-- MAQ quotation number on the RFQ itself, filled once the offer is submitted
alter table public.opportunities add column if not exists maq_quote_number text;
