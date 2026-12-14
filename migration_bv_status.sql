-- MAQ CRM: Bureau Veritas detail status, and keep the BV lead's view when BV records move to other owners.
-- 1) opportunities.bv_status: text picked from the "BV Status" list in the app
-- 2) A supervisor in Power & Business Development (Saad) can read and update every record of a
--    service principal (Bureau Veritas), whoever owns it. Nobody else's access changes.
--    A record with no principal linked counts as BV when it has a service line (118 imported lost RFQs).
-- Safe to re-run.
begin;
alter table opportunities add column if not exists bv_status text;

drop policy if exists "service lead read" on opportunities;
drop policy if exists "service lead update" on opportunities;
drop function if exists can_see_service_opp(uuid, uuid);

create or replace function can_see_service_opp(opp uuid, po_principal uuid, svc_line text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles me where me.id = auth.uid()
                  and me.role = 'supervisor' and me.department = 'Power & Business Development')
     and (exists (select 1 from principals p where p.id = po_principal and p.business_type = 'service')
       or exists (select 1 from opportunity_principals op join principals p on p.id = op.principal_id
                   where op.opportunity_id = opp and p.business_type = 'service')
       or (po_principal is null and coalesce(svc_line, '') <> ''
           and not exists (select 1 from opportunity_principals op where op.opportunity_id = opp)))
$$;

create policy "service lead read" on opportunities for select
  using (can_see_service_opp(id, po_principal_id, service_line));
create policy "service lead update" on opportunities for update
  using (can_see_service_opp(id, po_principal_id, service_line))
  with check (can_see_service_opp(id, po_principal_id, service_line));

notify pgrst, 'reload schema';
commit;
