-- MAQ CRM: quotations (pricing module).
-- Employees prepare a quotation; a quote approver (profiles.quote_approver) or an admin approves it
-- before it can be printed or marked as sent. The rules are enforced here, not only on the screen.
-- Safe to re-run. Letterhead, bank details and default terms are data and are NOT kept in this file.

alter table profiles add column if not exists quote_approver boolean not null default false;

create table if not exists quotations (
  id uuid primary key default gen_random_uuid(),
  quote_no text not null,
  revision int not null default 0,
  opportunity_id uuid references opportunities(id) on delete set null,
  customer_id uuid references customers(id) on delete set null,
  customer_name text not null default '',
  customer_address text, contact_person text, contact_title text, contact_email text, contact_mobile text,
  customer_ref text,
  quote_date date not null default current_date,
  currency text not null default 'PKR',
  items jsonb not null default '[]'::jsonb,
  discount_pct numeric not null default 0,
  tax_pct numeric not null default 18,
  total numeric not null default 0,
  manufacturer text, delivery_time text, payment_terms text, incoterms text, validity_date date,
  terms text,
  prepared_name text, prepared_title text, prepared_mobile text,
  status text not null default 'draft' check (status in ('draft','submitted','approved','returned','sent')),
  return_reason text,
  created_by uuid references profiles(id) on delete set null,
  submitted_at timestamptz,
  approved_by uuid references profiles(id) on delete set null,
  approved_at timestamptz,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (quote_no, revision)
);

-- the principal's own quotation number for this offer (internal; not printed)
alter table quotations add column if not exists principal_quote_no text;
-- markup on the unit cost that gives the unit price (the preparer types the cost)
alter table quotations add column if not exists margin_pct numeric not null default 23;

create table if not exists quote_settings (
  id int primary key default 1 check (id = 1),
  company_lines text not null default '',
  registration_lines text not null default '',
  bank_lines text not null default '',
  terms text not null default '',
  payment_terms text not null default '',
  delivery_time text not null default '',
  incoterms text not null default '',
  tax_pct numeric not null default 18
);

-- MAQINT FZC offers: which company issues the quote, and the FZC-only fields (ship to, warranty, freight and so on)
alter table quotations add column if not exists entity text not null default 'maq' check (entity in ('maq','fzc'));
alter table quotations add column if not exists extra jsonb not null default '{}'::jsonb;
alter table quote_settings add column if not exists fzc_company text not null default '';
alter table quote_settings add column if not exists fzc_bank text not null default '';

create or replace function is_quote_approver()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and (quote_approver or role = 'admin') and role <> 'director')
$$;

-- Next number in the YY/NNNN/INITIALS register, across everyone's quotations (null until the first one is typed)
create or replace function next_quote_number()
returns text language plpgsql stable security definer set search_path = public as $$
declare n int; initials text;
begin
  select max((substring(quote_no from '^[0-9]{2}/([0-9]{1,7})'))::int) into n from quotations;
  if n is null then return null; end if;
  select upper(string_agg(left(w, 1), '' order by i)) into initials
    from profiles p, regexp_split_to_table(trim(split_part(coalesce(p.full_name, ''), '@', 1)), '[\s._]+') with ordinality as t(w, i)
    where p.id = auth.uid() and w <> '';
  return to_char((now() at time zone 'Asia/Karachi')::date, 'YY') || '/' || (n + 1) || coalesce('/' || initials, '');
end $$;
grant execute on function next_quote_number() to authenticated;

create or replace function quotation_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  actor uuid := auth.uid();
  appr boolean;
  ignore text[] := array['status','updated_at','sent_at','submitted_at','approved_at','approved_by','return_reason'];
begin
  NEW.updated_at := now();
  if actor is null then return NEW; end if;   -- SQL editor / maintenance

  if TG_OP = 'UPDATE' then
    -- a deleted opportunity or customer only removes the link; that is always allowed
    if (to_jsonb(NEW) - array['opportunity_id','customer_id','updated_at']) = (to_jsonb(OLD) - array['opportunity_id','customer_id','updated_at'])
       and (NEW.opportunity_id is null or NEW.opportunity_id = OLD.opportunity_id)
       and (NEW.customer_id is null or NEW.customer_id = OLD.customer_id) then
      return NEW;
    end if;
  end if;

  appr := is_quote_approver();

  if TG_OP = 'INSERT' then
    NEW.created_by := actor;
    NEW.sent_at := null;
    if NEW.opportunity_id is null then raise exception 'Choose the RFQ this quotation is for'; end if;
    if NEW.status not in ('draft','submitted','approved') then raise exception 'A new quotation starts as a draft'; end if;
    if NEW.status = 'approved' and not appr then raise exception 'Only a quote approver or an admin can approve'; end if;
  else
    NEW.created_by := OLD.created_by;
    if OLD.status in ('approved','sent') then
      if not (OLD.status = 'approved' and NEW.status = 'sent')
         or (to_jsonb(NEW) - ignore) <> (to_jsonb(OLD) - ignore) then
        raise exception 'An approved quotation cannot be changed. Use Revise to make a new revision.';
      end if;
      if not appr and actor is distinct from OLD.created_by then raise exception 'Only the preparer or an approver can mark this as sent'; end if;
      NEW.approved_by := OLD.approved_by; NEW.approved_at := OLD.approved_at; NEW.submitted_at := OLD.submitted_at;
      NEW.return_reason := OLD.return_reason; NEW.sent_at := now();
      return NEW;
    end if;
    if NEW.status = 'sent' then raise exception 'A quotation has to be approved before it is sent'; end if;
    if not appr then
      if actor is distinct from OLD.created_by then raise exception 'Only the preparer or an approver can change this quotation'; end if;
      if NEW.status not in ('draft','submitted','returned') then raise exception 'Only a quote approver or an admin can approve'; end if;
      if OLD.status = 'submitted' and (NEW.status <> 'draft' or (to_jsonb(NEW) - ignore) <> (to_jsonb(OLD) - ignore)) then
        raise exception 'This quotation is waiting for approval. Withdraw it first to make changes.';
      end if;
      if NEW.status = 'returned' and OLD.status <> 'returned' then raise exception 'Only an approver can return a quotation'; end if;
    end if;
    NEW.sent_at := OLD.sent_at;
  end if;

  if NEW.status = 'approved' then NEW.approved_by := actor; NEW.approved_at := now();
  else NEW.approved_by := null; NEW.approved_at := null; end if;
  if NEW.status = 'submitted' and (TG_OP = 'INSERT' or OLD.status <> 'submitted') then NEW.submitted_at := now();
  elsif TG_OP = 'UPDATE' then NEW.submitted_at := OLD.submitted_at;
  end if;
  if NEW.status in ('submitted','approved') then NEW.return_reason := null; end if;
  return NEW;
end $$;

drop trigger if exists trg_quotation_guard on quotations;
create trigger trg_quotation_guard before insert or update on quotations
  for each row execute function quotation_guard();

alter table quotations enable row level security;
drop policy if exists "quotations read" on quotations;
drop policy if exists "quotations insert" on quotations;
drop policy if exists "quotations update" on quotations;
drop policy if exists "quotations delete" on quotations;
create policy "quotations read" on quotations for select using (
  created_by = auth.uid()
  or is_quote_approver()
  or exists (select 1 from profiles me where me.id = auth.uid() and me.role = 'director')
  or exists (select 1 from profiles p where p.id = quotations.created_by and p.reports_to = auth.uid())
  or (opportunity_id is not null and can_see_opp_id(opportunity_id))
);
create policy "quotations insert" on quotations for insert with check (
  is_not_director() and created_by = auth.uid()
);
create policy "quotations update" on quotations for update
  using (is_not_director() and (created_by = auth.uid() or is_quote_approver()))
  with check (is_not_director());
create policy "quotations delete" on quotations for delete using (
  is_not_director() and (
    (created_by = auth.uid() and status in ('draft','returned'))
    or exists (select 1 from profiles me where me.id = auth.uid() and me.role = 'admin'))
);

alter table quote_settings enable row level security;
drop policy if exists "quote settings read" on quote_settings;
drop policy if exists "quote settings write" on quote_settings;
create policy "quote settings read" on quote_settings for select using (auth.role() = 'authenticated');
create policy "quote settings write" on quote_settings for update using (is_quote_approver()) with check (is_quote_approver());

-- Notifications: to approvers when a quotation is sent for approval, to the preparer when it is approved or returned
alter table notifications add column if not exists quotation_id uuid references quotations(id) on delete cascade;

create or replace function notify_quotation_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  actor uuid := auth.uid();
  actor_name text; ref text;
begin
  if actor is null then return NEW; end if;
  if TG_OP = 'UPDATE' and NEW.status = OLD.status then return NEW; end if;
  select coalesce(nullif(full_name,''), split_part(email,'@',1)) into actor_name from profiles where id = actor;
  ref := NEW.quote_no || case when NEW.revision > 0 then ' Rev.' || NEW.revision else '' end;

  if NEW.status = 'submitted' then
    insert into notifications (user_id, kind, title, body, quotation_id)
    select p.id, 'quote', actor_name || ' sent quotation ' || ref || ' for approval',
           NEW.customer_name || ' · ' || NEW.currency || ' ' || to_char(NEW.total, 'FM999,999,999,990'), NEW.id
    from profiles p
    where p.id <> actor and p.role <> 'director'
      and (p.quote_approver or (p.role = 'admin' and not exists (select 1 from profiles x where x.quote_approver)));
  elsif NEW.status in ('approved','returned') and NEW.created_by is not null and NEW.created_by <> actor then
    insert into notifications (user_id, kind, title, body, quotation_id)
    values (NEW.created_by, 'quote',
      'Quotation ' || ref || case when NEW.status = 'approved' then ' was approved by ' else ' was returned by ' end || actor_name,
      case when NEW.status = 'returned' then NEW.return_reason else NEW.customer_name end, NEW.id);
  end if;
  return NEW;
exception when others then
  return NEW;   -- a notification problem must never block saving
end $$;

drop trigger if exists trg_notify_quotation on quotations;
create trigger trg_notify_quotation after insert or update on quotations
  for each row execute function notify_quotation_change();

do $$ begin
  alter publication supabase_realtime add table quotations;
exception when duplicate_object then null; when others then null;
end $$;

notify pgrst, 'reload schema';

select 'quotations ok: ' || (select count(*) from pg_policies where tablename = 'quotations') || ' policies, '
  || (select count(*) from pg_trigger where tgrelid = 'quotations'::regclass and not tgisinternal) || ' triggers' as r;
