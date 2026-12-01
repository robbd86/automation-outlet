create or replace function marketplace_private.reserve_photo_upload(owner_id uuid,target uuid,photo_slot integer) returns uuid language plpgsql security definer set search_path='' as $$
declare lease uuid;
begin
 if not marketplace_private.account_active(owner_id) or exists(select 1 from (select version from marketplace_private.policy_versions where approved_at is not null order by approved_at desc,version desc limit 1) v where not exists(select 1 from marketplace_private.policy_acceptances a where a.user_id=owner_id and a.version=v.version)) then raise exception 'Account unavailable' using errcode='42501';end if;
 if photo_slot is null or photo_slot not between 1 and 8 then raise exception 'Invalid photo slot';end if;
 perform pg_advisory_xact_lock(hashtextextended(owner_id::text,128));
 perform 1 from marketplace.listings where id=target and seller_id=owner_id and status='draft' for update;
 if not found then raise exception 'Draft unavailable' using errcode='42501';end if;
 if (select count(*) from marketplace_private.photo_upload_attempts where seller_id=owner_id and started_at>now()-interval '24 hours')>=100 then raise exception 'Daily photo upload limit reached';end if;
 if exists(select 1 from storage.objects where bucket_id='ao-listing-photos' and name=reserve_photo_upload.owner_id::text||'/'||target::text||'/'||photo_slot||'.jpg') then raise exception 'Photo slot already occupied';end if;
 insert into marketplace_private.photo_upload_attempts(seller_id,listing_id,slot) values(owner_id,target,photo_slot) returning id into lease;return lease;
end $$;
