alter table public.pos_stock add column photo_path text check(photo_path is null or (split_part(photo_path,'/',1)=owner_id::text and photo_path ~ '^[a-f0-9-]+/[a-f0-9-]+[.]png$'));
grant insert(photo_path),update(photo_path) on public.pos_stock to authenticated;
alter policy pos_photo_remove on storage.objects using (
 bucket_id='pos-menu-photos' and (storage.foldername(name))[1]=(select auth.uid())::text
 and not exists(select 1 from public.pos_menu m where m.photo_path=objects.name)
 and not exists(select 1 from public.pos_stock s where s.photo_path=objects.name)
);
