-- MAQ CRM: a director sees the departments set on their Team page ("Department" plus "Also covers"),
-- not every department. Still read-only. A director with no department set keeps seeing everything.
-- Covers records, their files, quotations and tasks. Admins still see all.
-- Set the departments on the Team page (admin only). Safe to re-run.
-- Run this file after migration_quotations.sql and migration_service_hidden_from_line.sql: it replaces
-- the quotations read policy and keeps the Bureau Veritas line rule in it.

create or replace function director_sees_dept(dept text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid() and me.role = 'director'
      and (   (coalesce(me.department, '') = '' and cardinality(me.extra_departments) = 0)
           or me.department = dept
           or dept = any(me.extra_departments))
  )
$$;

create or replace function can_see_opp(dept text, assignee uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid()
      and (
        me.role = 'admin'
        or (me.role = 'director' and director_sees_dept(dept))
        or dept is null
        or assignee = auth.uid()
        or (me.role = 'manager' and (me.department = dept or dept = any(me.extra_departments)))
        or (assignee is null and (me.department = dept or dept = any(me.extra_departments)))
        or (me.role in ('supervisor','manager') and assignee is not null
            and exists (select 1 from profiles rep where rep.id = assignee and rep.reports_to = me.id))
      )
  )
$$;

create or replace function can_see_opp_direct(dept text, assignee uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid()
      and (
        me.role = 'admin'
        or (me.role = 'director' and director_sees_dept(dept))
        or dept is null
        or assignee = auth.uid()
        or (me.role = 'manager' and (me.department = dept or dept = any(me.extra_departments)))
        or (assignee is null and (me.department = dept or dept = any(me.extra_departments)))
      )
  )
$$;

-- Tasks: a director sees tasks on records they can see, and tasks with no record when the creator is in their departments
create or replace function can_see_task(creator uuid, opp uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles me
    where me.id = auth.uid()
      and (
        me.role = 'admin'
        or creator = me.id
        or (me.role = 'director'
            and (case when opp is not null then can_see_opp_id(opp)
                      else director_sees_dept((select c.department from profiles c where c.id = creator)) end))
        or (me.role in ('supervisor','manager')
            and exists (select 1 from profiles c where c.id = creator and c.reports_to = me.id)
            and line_can_see(me.id, opp))
      )
  )
$$;

-- Quotations: directors see the ones on records they can see
drop policy if exists "quotations read" on quotations;
create policy "quotations read" on quotations for select using (
  created_by = auth.uid()
  or is_quote_approver()
  or (opportunity_id is null and exists (select 1 from profiles me where me.id = auth.uid() and me.role = 'director')
      and director_sees_dept((select c.department from profiles c where c.id = quotations.created_by)))
  or (exists (select 1 from profiles p where p.id = quotations.created_by and p.reports_to = auth.uid())
      and line_can_see(auth.uid(), quotations.opportunity_id))
  or (opportunity_id is not null and can_see_opp_id(opportunity_id))
);

notify pgrst, 'reload schema';
select 'directors: ' || coalesce(string_agg(split_part(email,'@',1) || ' = ' || coalesce(nullif(department,''),'all') || coalesce(' + ' || nullif(array_to_string(extra_departments, ' + '), ''), ''), ' ; '), 'none') as r
from profiles where role = 'director';
