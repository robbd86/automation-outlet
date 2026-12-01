begin;
create table marketplace_private.photo_upload_attempts(
 id uuid primary key default gen_random_uuid(),seller_id uuid not null references auth.users(id) on delete cascade,listing_id uuid not null references marketplace.listings(id) on delete cascade,slot integer not null check(slot between 1 and 8),started_at timestamptz not null default clock_timestamp(),finished_at timestamptz,status text not null default 'in_progress' check(status in('in_progress','stored','rejected'))
);
create unique index photo_upload_active_slot on marketplace_private.photo_upload_attempts(listing_id,slot) where status='in_progress';
create index photo_upload_seller_date on marketplace_private.photo_upload_attempts(seller_id,started_at);
alter table marketplace_private.photo_upload_attempts enable row level security;
revoke all on marketplace_private.photo_upload_attempts from public,anon,authenticated;
create function marketplace_private.reserve_photo_upload(owner_id uuid,target uuid,photo_slot integer) returns uuid language plpgsql security definer set search_path='' as $$
declare lease uuid;
begin
 if not marketplace_private.account_active(owner_id) or exists(select 1 from (select version from marketplace_private.policy_versions where approved_at is not null order by approved_at desc,version desc limit 1) v where not exists(select 1 from marketplace_private.policy_acceptances a where a.user_id=owner_id and a.version=v.version)) then raise exception 'Account unavailable' using errcode='42501';end if;
 if photo_slot is null or photo_slot not between 1 and 8 then raise exception 'Invalid photo slot';end if;
 perform pg_advisory_xact_lock(hashtextextended(owner_id::text,128));
 perform 1 from marketplace.listings where id=target and seller_id=owner_id and status='draft' for update;
 if not found then raise exception 'Draft unavailable' using errcode='42501';end if;
 if (select count(*) from marketplace_private.photo_upload_attempts where seller_id=owner_id and started_at>now()-interval '24 hours')>=100 then raise exception 'Daily photo upload limit reached';end if;
 if exists(select 1 from storage.objects where bucket_id='ao-listing-photos' and name=owner_id::text||'/'||target::text||'/'||photo_slot||'.jpg') then raise exception 'Photo slot already occupied';end if;
 insert into marketplace_private.photo_upload_attempts(seller_id,listing_id,slot) values(owner_id,target,photo_slot) returning id into lease;return lease;
end $$;
create function marketplace_private.finish_photo_upload(lease uuid,outcome text) returns void language plpgsql security definer set search_path='' as $$
begin
 if outcome not in('stored','rejected') or outcome is null then raise exception 'Invalid result';end if;
 update marketplace_private.photo_upload_attempts set status=outcome,finished_at=clock_timestamp() where id=lease and status='in_progress';
 if not found then raise exception 'Upload reservation unavailable';end if;
end $$;
create function marketplace_private.guard_pending_photo_upload() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status<>old.status and old.status='draft' and exists(select 1 from marketplace_private.photo_upload_attempts where listing_id=old.id and status='in_progress') then raise exception 'Photo upload still in progress; contact administrator if it does not finish';end if;
 return new;
end $$;
create trigger launch_guard_photo_upload before update of status on marketplace.listings for each row execute function marketplace_private.guard_pending_photo_upload();
create function marketplace.reserve_photo_upload(owner_id uuid,target uuid,photo_slot integer) returns uuid language sql security invoker set search_path='' as $$select marketplace_private.reserve_photo_upload(owner_id,target,photo_slot)$$;
create function marketplace.finish_photo_upload(lease uuid,outcome text) returns void language sql security invoker set search_path='' as $$select marketplace_private.finish_photo_upload(lease,outcome)$$;
revoke all on function marketplace_private.reserve_photo_upload(uuid,uuid,integer),marketplace_private.finish_photo_upload(uuid,text),marketplace_private.guard_pending_photo_upload(),marketplace.reserve_photo_upload(uuid,uuid,integer),marketplace.finish_photo_upload(uuid,text) from public,anon,authenticated;
grant execute on function marketplace_private.reserve_photo_upload(uuid,uuid,integer),marketplace_private.finish_photo_upload(uuid,text),marketplace.reserve_photo_upload(uuid,uuid,integer),marketplace.finish_photo_upload(uuid,text) to service_role;
commit;