-- MAQ CRM: a record with no department is no longer visible to everyone.
-- Safe to re-run. Run it again after any older migration that redefines can_see_opp or can_see_opp_direct,
-- because those versions still contain "or dept is null".

-- 1) Blank department: take the assignee's, else the creator's. "Department" first, then the first of "Also covers".
create or replace function opp_autotag() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.department, '') = '' then
    new.department := null;
    if new.assigned_to is not null then
      select coalesce(nullif(department, ''), extra_departments[1]) into new.department from profiles where id = new.assigned_to;
    end if;
    if new.department is null and tg_op = 'INSERT' and auth.uid() is not null then
      select coalesce(nullif(department, ''), extra_departments[1]) into new.department from profiles where id = auth.uid();
    end if;
  end if;
  return new;
end $$;

-- 2) Remove the "everyone sees it" rule, keeping the rest of each function as it is now
do $$
declare f record;
begin
  for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('can_see_opp', 'can_see_opp_direct') loop
    execute regexp_replace(pg_get_functiondef(f.oid), '\s+or dept is null', '', 'g');
  end loop;
end $$;

select 'functions still open to everyone: ' || count(*) as r
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.prosrc ~* 'or\s+dept(artment)?\s+is\s+null';
