-- Les photos : un dossier public en lecture, où l’on ne dépose que sous un nom réservé par la base une heure plus tôt au plus
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('photos', 'photos', true, 1500000, array['image/jpeg','image/png']) on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
drop policy if exists "Tiplus : dépôt réservé" on storage.objects;
create policy "Tiplus : dépôt réservé" on storage.objects for insert to anon, authenticated with check (bucket_id = 'photos' and public.tiplus_depot(name));
