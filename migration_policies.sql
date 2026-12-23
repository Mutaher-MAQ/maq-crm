-- MAQ CRM: company policies page. The PDFs live in a PRIVATE storage bucket, so nobody can
-- open them without signing in. Every signed-in user can read; only the admin can add,
-- replace or remove. Max 10 MB per PDF. Safe to re-run.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('policies', 'policies', false, 10485760, array['application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 10485760, allowed_mime_types = array['application/pdf'];

drop policy if exists "policies read" on storage.objects;
drop policy if exists "policies insert" on storage.objects;
drop policy if exists "policies update" on storage.objects;
drop policy if exists "policies delete" on storage.objects;

create policy "policies read" on storage.objects for select to authenticated
  using (bucket_id = 'policies');
create policy "policies insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'policies' and exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'admin'));
create policy "policies update" on storage.objects for update to authenticated
  using (bucket_id = 'policies' and exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'admin'))
  with check (bucket_id = 'policies' and exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'admin'));
create policy "policies delete" on storage.objects for delete to authenticated
  using (bucket_id = 'policies' and exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'admin'));
