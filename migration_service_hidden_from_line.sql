-- MAQ CRM: a line manager does not see the service-principal (Bureau Veritas) work of the people who report to them,
-- unless the manager belongs to Power & Business Development.
-- Example: Abdul Basit reports to Talha (Electrical) but also looks after BV cases Talha has no part in.
-- Talha keeps seeing Basit's other records; Basit's BV records, their files, quotations, tasks and overdue alerts
-- stop reaching Talha. The BV lead (Saad) and admins and directors are not affected.
-- A record counts as BV when its PO or RFQ principal is a service principal, or it has a service line and no principal.
-- If you re-run migration_quotations.sql later, run this file again afterwards (it replaces the quotations read policy).
-- Safe to re-run.

create or replace function is_service_opp(opp uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from opportunities o
    where o.id = opp and (
      exists (select 1 from principals p where p.id = o.po_principal_id and p.business_type = 'service')
      or exists (select 1 from opportunity_principals op join principals p on p.id = op.principal_id
                  where op.opportunity_id = o.id and p.business_type = 'service')
      or (o.po_principal_id is null and coalesce(o.service_line, '') <> ''
          and not exists (select 1 from opportunity_principals op where op.opportunity_id = o.id))
    )
  )
$$;

-- May this person see the record because of the reporting line?
create or replace function line_can_see(viewer uuid, opp uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select opp is null or not is_service_opp(opp)
      or exists (select 1 from profiles v where v.id = viewer
                  and (v.department = 'Power & Business Development' or v.role in ('admin','director')))
$$;

-- Everything except the reporting-line rule
create or replace function can_see_opp_direct(dept text, assignee uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid()
      and (
        me.role in ('admin','director')
        or dept is null
        or assignee = auth.uid()
        or (me.role = 'manager' and (me.department = dept or dept = any(me.extra_departments)))
        or (assignee is null and (me.department = dept or dept = any(me.extra_departments)))
      )
  )
$$;

create or replace function can_see_opp_full(opp uuid, dept text, assignee uuid, po_principal uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select can_see_opp_direct(dept, assignee)
    or (can_see_opp(dept, assignee) and line_can_see(auth.uid(), opp))
    or exists (
      select 1 from profiles me
      where me.id = auth.uid()
        and cardinality(me.extra_principals) > 0
        and (
          po_principal = any(me.extra_principals)
          or exists (
            select 1 from opportunity_principals op
            where op.opportunity_id = opp and op.principal_id = any(me.extra_principals)
          )
        )
    )
$$;

-- Tasks linked to such a record
create or replace function can_see_task(creator uuid, opp uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid()
      and (
        me.role in ('admin','director')
        or creator = me.id
        or (me.role in ('supervisor','manager')
            and exists (select 1 from profiles c where c.id = creator and c.reports_to = me.id)
            and line_can_see(me.id, opp))
      )
  )
$$;
drop policy if exists "tasks read own" on tasks;
drop policy if exists "tasks update" on tasks;
drop policy if exists "tasks delete" on tasks;
create policy "tasks read own" on tasks for select using (can_see_task(created_by, opportunity_id));
create policy "tasks update" on tasks for update
  using (is_not_director() and can_see_task(created_by, opportunity_id))
  with check (is_not_director() and can_see_task(created_by, opportunity_id));
create policy "tasks delete" on tasks for delete
  using (is_not_director() and can_see_task(created_by, opportunity_id));

-- Quotations on such a record
drop policy if exists "quotations read" on quotations;
create policy "quotations read" on quotations for select using (
  created_by = auth.uid()
  or is_quote_approver()
  or exists (select 1 from profiles me where me.id = auth.uid() and me.role = 'director')
  or (exists (select 1 from profiles p where p.id = quotations.created_by and p.reports_to = auth.uid())
      and line_can_see(auth.uid(), quotations.opportunity_id))
  or (opportunity_id is not null and can_see_opp_id(opportunity_id))
);

-- Alerts: no "team" notification to a line manager about a record they cannot see
do $$
declare d text;
begin
  d := pg_get_functiondef('notify_opportunity_change()'::regprocedure);
  if d like '%line_can_see%' then null;
  else
    if position('if sup is not null and sup <> actor and (TG_OP' in d) = 0 then raise exception 'notify_opportunity_change has changed; not patched'; end if;
    d := replace(d, 'if sup is not null and sup <> actor and (TG_OP', 'if sup is not null and sup <> actor and line_can_see(sup, NEW.id) and (TG_OP');
    execute d;
  end if;

  d := pg_get_functiondef('generate_due_notifications()'::regprocedure);
  if d like '%line_can_see%' then null;
  else
    if position('if sup_role not in (''supervisor'',''manager'',''admin'',''director'') then sup := null; end if;' in d) = 0 then raise exception 'generate_due_notifications has changed; not patched'; end if;
    d := replace(d, 'if sup_role not in (''supervisor'',''manager'',''admin'',''director'') then sup := null; end if;',
      'if sup_role not in (''supervisor'',''manager'',''admin'',''director'') then sup := null; end if; if sup is not null and not line_can_see(sup, r.id) then sup := null; end if;');
    execute d;
  end if;
end $$;

-- Clear alerts already sent to a line manager about such records
delete from notifications n
 where n.kind = 'team' and n.opportunity_id is not null and not line_can_see(n.user_id, n.opportunity_id);

notify pgrst, 'reload schema';

select 'service records: ' || (select count(*) from opportunities where is_service_opp(id)) as r;
