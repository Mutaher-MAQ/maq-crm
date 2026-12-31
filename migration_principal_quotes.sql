-- Principal quotations on a quotation: the file is attached to the RFQ and tagged, so the approver can check
-- the pricing against it. Sending for approval needs at least one.
-- Safe to re-run. Run it again after migration_attachments.sql (it replaces the file policies) and
-- after migration_finance_quotes.sql on a fresh database (it uses is_finance_quoter).
begin;

alter table opportunity_files add column if not exists kind text;

drop policy if exists "files insert" on opportunity_files;
create policy "files insert" on opportunity_files for insert
  with check (can_see_opp_id(opportunity_id) and (is_not_director() or (is_finance_quoter() and kind = 'principal_quote')));
drop policy if exists "files delete" on opportunity_files;
create policy "files delete" on opportunity_files for delete
  using (can_see_opp_id(opportunity_id) and (is_not_director() or (is_finance_quoter() and kind = 'principal_quote')));

-- Only the tag can be changed, so a file already on the RFQ can be marked as the principal's quotation
drop policy if exists "files update" on opportunity_files;
create policy "files update" on opportunity_files for update
  using (can_see_opp_id(opportunity_id) and (is_not_director() or is_finance_quoter()))
  with check (can_see_opp_id(opportunity_id) and (is_not_director() or is_finance_quoter()));
revoke update on opportunity_files from authenticated, anon;
grant update (kind) on opportunity_files to authenticated;

drop policy if exists "po files insert" on storage.objects;
create policy "po files insert" on storage.objects for insert
  with check (bucket_id = 'po-files' and can_see_opp_id(((storage.foldername(name))[1])::uuid)
              and (is_not_director() or is_finance_quoter()));
drop policy if exists "po files delete" on storage.objects;
create policy "po files delete" on storage.objects for delete
  using (bucket_id = 'po-files' and can_see_opp_id(((storage.foldername(name))[1])::uuid)
         and (is_not_director() or (is_finance_quoter() and not exists (
               select 1 from opportunity_files f where f.storage_path = objects.name and f.kind is distinct from 'principal_quote'))));

create or replace function quotation_needs_principal_quote()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;   -- SQL editor / maintenance
  if new.status = 'submitted' and (tg_op = 'INSERT' or old.status <> 'submitted')
     and not exists (select 1 from opportunity_files where opportunity_id = new.opportunity_id and kind = 'principal_quote') then
    raise exception 'Attach the principal quotation before sending for approval';
  end if;
  return new;
end $$;
drop trigger if exists trg_quote_principal on quotations;
create trigger trg_quote_principal before insert or update on quotations
  for each row execute function quotation_needs_principal_quote();

commit;
