begin;
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema extensions;
create table marketplace_private.notification_auto_settings(
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 start_at timestamptz not null default clock_timestamp()
);
insert into marketplace_private.notification_auto_settings(singleton) values(true);
alter table marketplace_private.notification_auto_settings enable row level security;
revoke all on marketplace_private.notification_auto_settings from public,anon,authenticated;
do $$begin
 if not exists(select 1 from vault.secrets where name='ao_marketplace_cron_token') then
 perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'ao_marketplace_cron_token','Private notification scheduler credential');
 end if;
end$$;
create function marketplace_private.auto_token_valid(token text) returns boolean language sql stable security definer set search_path='' as $$
select coalesce(length(token)=64 and exists(select 1 from vault.decrypted_secrets s where s.name='ao_marketplace_cron_token' and extensions.digest(s.decrypted_secret,'sha256')=extensions.digest(token,'sha256')),false)
$$;
create function marketplace.auto_token_valid(token text) returns boolean language sql security invoker set search_path='' as $$select marketplace_private.auto_token_valid(token)$$;
create function marketplace_private.auto_pending(allowed_emails text[]) returns table(notification_id uuid) language sql security definer set search_path='' as $$
select q.id from marketplace_private.notification_outbox q
join marketplace_private.notification_auto_settings s on s.singleton and s.enabled and q.created_at>=s.start_at
join auth.users u on u.id=q.recipient_id
where cardinality(allowed_emails) between 1 and 2 and lower(u.email)=any(allowed_emails)
and u.email_confirmed_at is not null and not u.is_anonymous
and not exists(select 1 from marketplace_private.notification_test_delivery d where d.notification_id=q.id)
and (select count(*) from marketplace_private.notification_test_delivery d where d.claimed_at>now()-interval '24 hours')<5
order by q.created_at limit 3
$$;
create function marketplace.auto_pending(allowed_emails text[]) returns table(notification_id uuid) language sql security invoker set search_path='' as $$select * from marketplace_private.auto_pending(allowed_emails)$$;
revoke all on function marketplace_private.auto_token_valid(text),marketplace_private.auto_pending(text[]),marketplace.auto_token_valid(text),marketplace.auto_pending(text[]) from public,anon,authenticated;
grant execute on function marketplace_private.auto_token_valid(text),marketplace_private.auto_pending(text[]),marketplace.auto_token_valid(text),marketplace.auto_pending(text[]) to service_role;
create function marketplace_private.auto_expiry() returns integer language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 if not exists(select 1 from marketplace_private.notification_auto_settings where singleton and enabled) then return 0;end if;
 insert into marketplace_private.notification_outbox(recipient_id,event_type,event_key,subject,body)
 select l.seller_id,'listing_expiry','listing_expiry:'||l.id::text||':'||extract(epoch from l.expires_at)::text,'Your marketplace advert expires soon','An AO Marketplace advert expires within seven days. Sign in to My listings to check your advert.'
 from marketplace.listings l join auth.users u on u.id=l.seller_id
 where l.status='published' and l.expires_at>now() and l.expires_at<=now()+interval '7 days'
 and marketplace_private.seller_is_approved(l.seller_id) and u.email_confirmed_at is not null and not u.is_anonymous and u.email is not null
 on conflict(event_key) do nothing;
 get diagnostics n=row_count;return n;
end $$;
create function marketplace_private.run_notification_schedule() returns bigint language plpgsql security definer set search_path='' as $$
declare request_id bigint;
begin
 if not exists(select 1 from marketplace_private.notification_auto_settings where singleton and enabled) then return null;end if;
 if not exists(select 1 from marketplace_private.notification_outbox q join marketplace_private.notification_auto_settings s on s.singleton and q.created_at>=s.start_at where not exists(select 1 from marketplace_private.notification_test_delivery d where d.notification_id=q.id)) then return null;end if;
 if (select count(*) from marketplace_private.notification_test_delivery where claimed_at>now()-interval '24 hours')>=5 then return null;end if;
 select net.http_post(url:='https://hsitmryzukpldqenfhcu.supabase.co/functions/v1/ao-notification-auto',headers:=jsonb_build_object('Content-Type','application/json','x-ao-scheduler-token',(select decrypted_secret from vault.decrypted_secrets where name='ao_marketplace_cron_token')),body:='{}'::jsonb,timeout_milliseconds:=45000) into request_id;
 return request_id;
end $$;
revoke all on function marketplace_private.auto_expiry(),marketplace_private.run_notification_schedule() from public,anon,authenticated;
select cron.schedule('ao-marketplace-notifications','*/5 * * * *','select marketplace_private.run_notification_schedule()');
select cron.schedule('ao-marketplace-expiry','0 8 * * *','select marketplace_private.auto_expiry()');
commit;