-- A note from the team to Finance on a quotation. Not printed. It is added to the approval alert.
-- Run after migration_quotations.sql (re-run this one if that one is run again).
begin;

alter table quotations add column if not exists finance_note text;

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
           NEW.customer_name || ' · ' || NEW.currency || ' ' || to_char(NEW.total, 'FM999,999,999,990')
             || coalesce(' · Note: ' || nullif(left(trim(NEW.finance_note), 300), ''), ''), NEW.id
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

commit;
