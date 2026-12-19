alter table public.pos_menu
 add column category text not null default 'Uncategorized' check (length(btrim(category)) between 1 and 40),
 add column photo_path text check (photo_path is null or (split_part(photo_path,'/',1)=owner_id::text and photo_path ~ '^[a-f0-9-]+/[a-f0-9-]+[.]png$'));
grant insert(category,photo_path),update(category,photo_path) on public.pos_menu to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('pos-menu-photos','pos-menu-photos',false,5242880,array['image/png']);

create policy pos_photo_read on storage.objects for select to authenticated
 using (bucket_id='pos-menu-photos' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy pos_photo_upload on storage.objects for insert to authenticated
 with check (bucket_id='pos-menu-photos' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy pos_photo_remove on storage.objects for delete to authenticated
 using (bucket_id='pos-menu-photos' and (storage.foldername(name))[1]=(select auth.uid())::text
 and not exists(select 1 from public.pos_menu m where m.photo_path=objects.name));
