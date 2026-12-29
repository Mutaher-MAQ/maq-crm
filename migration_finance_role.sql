-- Finance Manager role: sees everything, can approve quotations (with the "Approves quotations" tick),
-- and cannot change any other record. Run after migration_director_departments.sql and
-- migration_service_hidden_from_line.sql; run it again if either of those is re-run.
alter table profiles drop constraint if exists profiles_role_check;
alter table profiles add constraint profiles_role_check
  check (role in ('employee','supervisor','manager','director','finance','admin'));

-- Edit the live function definitions in place, so the department and Bureau Veritas rules stay as they are:
-- finance sees what an admin sees, and is read-only wherever a director is.
do $$
declare f record; d text; done int;
begin
  for f in select p.oid from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosrc not like '%finance%'
      and p.proname in ('can_see_opp','can_see_opp_direct','can_see_task','line_can_see','is_not_director')
  loop
    d := pg_get_functiondef(f.oid);
    d := replace(d, $a$me.role = 'admin'$a$, $b$me.role in ('admin','finance')$b$);
    d := replace(d, $a$('admin','director')$a$, $b$('admin','director','finance')$b$);
    d := replace(d, $a$role = 'director')$a$, $b$role in ('director','finance'))$b$);
    execute d;
  end loop;
  select count(*) into done from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosrc like '%finance%'
      and p.proname in ('can_see_opp','can_see_opp_direct','can_see_task','line_can_see','is_not_director');
  if done <> 6 then raise exception 'Expected 6 functions to know the finance role, found %', done; end if;
end $$;

-- An approver must be able to approve or return a quote even though finance is otherwise read-only
drop policy if exists "quotations update" on quotations;
create policy "quotations update" on quotations for update
  using ((is_not_director() and created_by = auth.uid()) or is_quote_approver())
  with check (is_not_director() or is_quote_approver());
