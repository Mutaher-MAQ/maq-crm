-- Full quotation access for the finance manager (role finance with the "Approves quotations" tick):
-- create, edit, approve, return, delete, revise and mark as sent. Everything else stays view only.
-- Safe to re-run. Run it again after migration_quotations.sql, which replaces the insert and delete policies.
begin;

create or replace function is_finance_quoter()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'finance' and quote_approver)
$$;

drop policy if exists "quotations insert" on quotations;
create policy "quotations insert" on quotations for insert
  with check ((is_not_director() or is_finance_quoter()) and created_by = auth.uid());

drop policy if exists "quotations delete" on quotations;
create policy "quotations delete" on quotations for delete using (
  is_finance_quoter()
  or (is_not_director() and ((created_by = auth.uid() and status in ('draft', 'returned'))
      or exists (select 1 from profiles me where me.id = auth.uid() and me.role = 'admin')))
);

-- Marking a quotation as sent records the offer on its RFQ. Finance cannot edit RFQs directly,
-- so this does only that, and only for a quotation already marked as sent.
create or replace function finance_mark_rfq_sent(q uuid, quote_ref text, note text)
returns void language plpgsql security definer set search_path = public as $$
declare x quotations%rowtype;
begin
  if not is_finance_quoter() then raise exception 'Only the finance approver can do this'; end if;
  select * into x from quotations where id = q and status = 'sent';
  if not found then return; end if;
  update opportunities
     set rfq_status = 'offer_submitted', po_value = x.total, currency = x.currency,
         maq_quote_number = quote_ref, maqint_fzc = coalesce(maqint_fzc, false) or x.entity = 'fzc'
   where id = x.opportunity_id and pipeline_stage = 'rfq' and coalesce(win_lose, 'pending') = 'pending';
  if found then
    insert into activities (opportunity_id, type, note) values (x.opportunity_id, 'note', note);
  end if;
end $$;
revoke execute on function finance_mark_rfq_sent(uuid, text, text) from public, anon;
grant execute on function finance_mark_rfq_sent(uuid, text, text) to authenticated;

commit;
