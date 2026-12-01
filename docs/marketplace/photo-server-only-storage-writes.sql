begin;
drop policy ao_photo_own_create on storage.objects;
create policy ao_photo_server_only_insert on storage.objects as restrictive for insert to anon,authenticated with check(bucket_id<>'ao-listing-photos');
create policy ao_photo_server_only_update on storage.objects as restrictive for update to anon,authenticated using(bucket_id<>'ao-listing-photos') with check(bucket_id<>'ao-listing-photos');
commit;