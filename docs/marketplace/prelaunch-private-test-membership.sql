begin;
create table marketplace_private.preview_members(user_id uuid primary key references auth.users(id) on delete cascade,admitted_at timestamptz not null default now());
alter table marketplace_private.preview_members enable row level security;
revoke all on marketplace_private.preview_members from public,anon,authenticated;
do $$begin
 if (select count(*) from auth.users where email_confirmed_at is not null and not is_anonymous)<>2 then raise exception 'Unexpected test account count; manual admission required';end if;
 insert into marketplace_private.preview_members(user_id) select id from auth.users where email_confirmed_at is not null and not is_anonymous;
 if exists(select 1 from marketplace_private.admin_members a where not exists(select 1 from marketplace_private.preview_members p where p.user_id=a.user_id)) then raise exception 'Admin not in preview allowlist';end if;
end $$;
create or replace function marketplace_private.verified_user() returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from auth.users u join marketplace_private.preview_members p on p.user_id=u.id where u.id=(select auth.uid()) and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()))
$$;
create policy preview_anon_no_listing_access on marketplace.listings as restrictive for select to anon using(false);
create policy preview_anon_no_image_access on marketplace.listing_images as restrictive for select to anon using(false);
revoke execute on function marketplace_private.seller_is_approved(uuid) from anon;
-- Remove the anonymous branch's reliance on the revoked helper by replacing its policy.
drop policy listing_visible on marketplace.listings;
create policy listing_visible on marketplace.listings for select to authenticated using(status='published' and expires_at>now() and marketplace_private.seller_is_approved(seller_id));
drop policy image_visible on marketplace.listing_images;
create policy image_visible on marketplace.listing_images for select to authenticated using(exists(select 1 from marketplace.listings l where l.id=listing_images.listing_id and l.status='published' and l.expires_at>now() and marketplace_private.seller_is_approved(l.seller_id)));
commit;