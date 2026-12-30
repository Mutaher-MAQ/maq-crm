-- Stamp and signature printed on approved MAQINT FZC quotations.
-- The image itself is NOT in this file (the repository is public); it is saved into quote_seals separately.
-- Nobody can read the table directly. The function hands the image out only for an approved or sent
-- quotation that the signed-in person can see. Safe to re-run.
begin;

create table if not exists quote_seals (entity text primary key, image text not null);
alter table quote_seals enable row level security;
revoke all on quote_seals from anon, authenticated;

create or replace function quote_seal(q uuid)
returns text language sql stable security definer set search_path = public as $$
  select s.image from quotations x join quote_seals s on s.entity = x.entity
  where x.id = q and x.status in ('approved', 'sent')
    and (x.created_by = auth.uid() or is_quote_approver()
         or (x.opportunity_id is not null and can_see_opp_id(x.opportunity_id)))
$$;
revoke execute on function quote_seal(uuid) from public, anon;
grant execute on function quote_seal(uuid) to authenticated;

commit;
