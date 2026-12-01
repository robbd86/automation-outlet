begin;
create table marketplace_private.account_restrictions(user_id uuid primary key references auth.users(id) on delete cascade,restricted_at timestamptz not null default clock_timestamp(),restricted_by uuid not null references auth.users(id),reason text not null check(char_length(trim(reason)) between 1 and 500));
create table marketplace_private.security_events(id bigint generated always as identity primary key,actor_id uuid not null references auth.users(id),event_type text not null,target_id uuid,detail text not null,created_at timestamptz not null default clock_timestamp());
create table marketplace_private.launch_security_settings(singleton boolean primary key default true check(singleton),messaging_paused boolean not null default false,notifications_paused boolean not null default false,admin_mfa_required boolean not null default false);
insert into marketplace_private.launch_security_settings(singleton) values(true);
alter table marketplace_private.account_restrictions enable row level security;
alter table marketplace_private.security_events enable row level security;
alter table marketplace_private.launch_security_settings enable row level security;
revoke all on marketplace_private.account_restrictions,marketplace_private.security_events,marketplace_private.launch_security_settings from public,anon,authenticated;
create function marketplace_private.account_active(target uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from auth.users u join marketplace_private.preview_members p on p.user_id=u.id where u.id=target and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from marketplace_private.account_restrictions r where r.user_id=u.id))
$$;
create or replace function marketplace_private.verified_user() returns boolean language sql stable security definer set search_path='' as $$select marketplace_private.account_active(auth.uid())$$;
create or replace function marketplace_private.seller_is_approved(uid uuid) returns boolean language sql stable security definer set search_path='' as $$select marketplace_private.account_active(uid) and exists(select 1 from marketplace.seller_approvals a where a.user_id=uid and a.revoked_at is null)$$;
create or replace function marketplace_private.is_admin() returns boolean language sql stable security definer set search_path='' as $$
select marketplace_private.verified_user() and exists(select 1 from marketplace_private.admin_members where user_id=auth.uid()) and exists(select 1 from marketplace_private.launch_security_settings s where s.singleton and (not s.admin_mfa_required or ((auth.jwt()->>'aal')='aal2' and exists(select 1 from auth.mfa_factors f where f.user_id=auth.uid() and f.status='verified'))))
$$;
create function marketplace_private.security_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not marketplace_private.verified_user() or not exists(select 1 from marketplace_private.admin_members where user_id=auth.uid()) then raise exception 'Administrator account required' using errcode='42501';end if;
 return (select jsonb_build_object('mfa_required',admin_mfa_required,'mfa_enrolled',exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'),'aal2',coalesce(auth.jwt()->>'aal'='aal2',false),'messaging_paused',messaging_paused,'notifications_paused',notifications_paused) from marketplace_private.launch_security_settings where singleton);
end $$;
create function marketplace_private.require_admin_mfa() returns void language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.verified_user() or not exists(select 1 from marketplace_private.admin_members where user_id=auth.uid()) or coalesce(auth.jwt()->>'aal','')<>'aal2' or not exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified') then raise exception 'Verified administrator MFA session required' using errcode='42501';end if;
 update marketplace_private.launch_security_settings set admin_mfa_required=true where singleton and not admin_mfa_required;
 if found then insert into marketplace_private.security_events(actor_id,event_type,detail) values(auth.uid(),'admin_mfa_required','Administrator MFA enforcement enabled');end if;
end $$;
create function marketplace_private.admin_security_switch(control text,paused boolean,reason text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
 if paused is null or reason is null or char_length(trim(reason)) not between 1 and 500 or control not in('messaging','notifications') then raise exception 'Invalid switch or reason';end if;
 if control='messaging' then update marketplace_private.launch_security_settings set messaging_paused=paused where singleton;
 else update marketplace_private.launch_security_settings set notifications_paused=paused where singleton;end if;
 insert into marketplace_private.security_events(actor_id,event_type,detail) values(auth.uid(),control||case when paused then '_paused' else '_resumed' end,trim(reason));
end $$;
create function marketplace_private.admin_account_restriction(target uuid,restrict_access boolean,reason text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
 if target is null or restrict_access is null or reason is null or char_length(trim(reason)) not between 1 and 500 or exists(select 1 from marketplace_private.admin_members where user_id=target) or not exists(select 1 from marketplace_private.preview_members where user_id=target) then raise exception 'Target unavailable or reason missing';end if;
 perform 1 from marketplace.profiles where user_id=target for update;
 if restrict_access then
 insert into marketplace_private.account_restrictions(user_id,restricted_by,reason) values(target,auth.uid(),trim(reason)) on conflict(user_id) do update set restricted_at=clock_timestamp(),restricted_by=auth.uid(),reason=excluded.reason;
 update marketplace.seller_approvals set revoked_at=now() where user_id=target and revoked_at is null;
 update marketplace.listings set status='withdrawn',expires_at=null where seller_id=target and status='published';
 update marketplace.wanted_parts set status='closed',expires_at=null,updated_at=clock_timestamp() where buyer_id=target and status in('published','pending');
 else delete from marketplace_private.account_restrictions where user_id=target;end if;
 insert into marketplace_private.security_events(actor_id,event_type,target_id,detail) values(auth.uid(),case when restrict_access then 'account_restricted' else 'account_reinstated' end,target,trim(reason));
end $$;
create function marketplace_private.admin_security_accounts() returns table(user_id uuid,company_name text,display_name text,restricted boolean) language plpgsql stable security definer set search_path='' as $$
begin if not marketplace_private.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
 return query select p.user_id,coalesce(f.company_name,'No profile'),coalesce(f.display_name,'No profile'),exists(select 1 from marketplace_private.account_restrictions r where r.user_id=p.user_id) from marketplace_private.preview_members p left join marketplace.profiles f on f.user_id=p.user_id where not exists(select 1 from marketplace_private.admin_members a where a.user_id=p.user_id);
end $$;
create or replace function marketplace_private.guard_blocked_contact() returns trigger language plpgsql security definer set search_path='' as $$
declare a uuid;b uuid;
begin
 if exists(select 1 from marketplace_private.launch_security_settings where singleton and messaging_paused) then raise exception 'Messaging temporarily unavailable' using errcode='42501';end if;
 if tg_table_name='enquiries' then a:=new.buyer_id;select seller_id into b from marketplace.listings where id=new.listing_id;
 elsif tg_table_name='enquiry_replies' then select e.buyer_id,l.seller_id into a,b from marketplace.enquiries e join marketplace.listings l on l.id=e.listing_id where e.id=new.enquiry_id;
 elsif tg_table_name='wanted_threads' then a:=new.buyer_id;b:=new.supplier_id;
 elsif tg_table_name='wanted_messages' then select buyer_id,supplier_id into a,b from marketplace.wanted_threads where id=new.thread_id;
 end if;
 if not marketplace_private.account_active(a) or not marketplace_private.account_active(b) or exists(select 1 from marketplace_private.user_blocks where (blocker_id=a and blocked_id=b) or (blocker_id=b and blocked_id=a)) then raise exception 'Contact unavailable' using errcode='42501';end if;
 return new;
end $$;
create function marketplace_private.guard_notification_claim() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from marketplace_private.launch_security_settings where singleton and notifications_paused) then raise exception 'Notifications paused' using errcode='42501';end if;
 if not exists(select 1 from marketplace_private.notification_outbox q where q.id=new.notification_id and marketplace_private.account_active(q.recipient_id)) then raise exception 'Recipient unavailable' using errcode='42501';end if;
 return new;
end $$;
create trigger launch_guard_notification_claim before insert on marketplace_private.notification_test_delivery for each row execute function marketplace_private.guard_notification_claim();
create function marketplace_private.limit_listing_creation() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then return new;end if;
 if not marketplace_private.verified_user() or new.seller_id<>auth.uid() then raise exception 'Listing creation unavailable' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(new.seller_id::text,103));
 if (select count(*) from marketplace.listings where seller_id=new.seller_id and created_at>now()-interval '24 hours')>=300 then raise exception 'Daily listing limit reached';end if;
 return new;
end $$;
create trigger launch_limit_listing_creation before insert on marketplace.listings for each row execute function marketplace_private.limit_listing_creation();
create function marketplace_private.recheck_seller_identity() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.company_name is distinct from old.company_name and exists(select 1 from marketplace.seller_approvals a where a.user_id=old.user_id and a.revoked_at is null) then
 update marketplace.seller_approvals set revoked_at=now() where user_id=old.user_id;
 update marketplace.listings set status='withdrawn',expires_at=null where seller_id=old.user_id and status='published';
 insert into marketplace_private.security_events(actor_id,event_type,target_id,detail) values(old.user_id,'seller_identity_recheck',old.user_id,'Business name changed; seller approval revoked');
 end if;
 return new;
end $$;
create trigger launch_recheck_seller_identity after update of company_name on marketplace.profiles for each row execute function marketplace_private.recheck_seller_identity();
create function marketplace.security_status() returns jsonb language sql stable security invoker set search_path='' as $$select marketplace_private.security_status()$$;
create function marketplace.require_admin_mfa() returns void language sql security invoker set search_path='' as $$select marketplace_private.require_admin_mfa()$$;
create function marketplace.admin_security_switch(control text,paused boolean,reason text) returns void language sql security invoker set search_path='' as $$select marketplace_private.admin_security_switch(control,paused,reason)$$;
create function marketplace.admin_account_restriction(target uuid,restrict_access boolean,reason text) returns void language sql security invoker set search_path='' as $$select marketplace_private.admin_account_restriction(target,restrict_access,reason)$$;
create function marketplace.admin_security_accounts() returns table(user_id uuid,company_name text,display_name text,restricted boolean) language sql stable security invoker set search_path='' as $$select * from marketplace_private.admin_security_accounts()$$;
revoke all on function marketplace_private.account_active(uuid),marketplace_private.guard_notification_claim(),marketplace_private.limit_listing_creation(),marketplace_private.recheck_seller_identity(),marketplace_private.security_status(),marketplace_private.require_admin_mfa(),marketplace_private.admin_security_switch(text,boolean,text),marketplace_private.admin_account_restriction(uuid,boolean,text),marketplace_private.admin_security_accounts(),marketplace.security_status(),marketplace.require_admin_mfa(),marketplace.admin_security_switch(text,boolean,text),marketplace.admin_account_restriction(uuid,boolean,text),marketplace.admin_security_accounts() from public,anon,authenticated;
grant execute on function marketplace_private.security_status(),marketplace_private.require_admin_mfa(),marketplace_private.admin_security_switch(text,boolean,text),marketplace_private.admin_account_restriction(uuid,boolean,text),marketplace_private.admin_security_accounts(),marketplace.security_status(),marketplace.require_admin_mfa(),marketplace.admin_security_switch(text,boolean,text),marketplace.admin_account_restriction(uuid,boolean,text),marketplace.admin_security_accounts() to authenticated;
commit;