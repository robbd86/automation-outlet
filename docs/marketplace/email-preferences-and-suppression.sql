begin;
create table marketplace_private.email_preferences(user_id uuid primary key references auth.users(id) on delete cascade,message_alerts boolean not null default true,expiry_alerts boolean not null default true,message_after timestamptz not null default '-infinity',expiry_after timestamptz not null default '-infinity',updated_at timestamptz not null default clock_timestamp());
create table marketplace_private.email_suppressions(email_hash bytea primary key,reason text not null check(reason in ('bounced','complained','manual')),created_at timestamptz not null default clock_timestamp());
create table marketplace_private.email_delivery_observations(notification_id uuid primary key references marketplace_private.notification_test_delivery(notification_id) on delete cascade,provider_status text not null check(provider_status in ('delivered','bounced','complained','failed','delayed','sent')),observed_at timestamptz not null default clock_timestamp());
alter table marketplace_private.email_preferences enable row level security;
alter table marketplace_private.email_suppressions enable row level security;
alter table marketplace_private.email_delivery_observations enable row level security;
revoke all on marketplace_private.email_preferences,marketplace_private.email_suppressions,marketplace_private.email_delivery_observations from public,anon,authenticated;
alter table marketplace_private.notification_test_delivery add column recipient_hash bytea;
create function marketplace_private.notification_eligible(target uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from marketplace_private.notification_outbox q join auth.users u on u.id=q.recipient_id left join marketplace_private.email_preferences p on p.user_id=u.id
where q.id=target and marketplace_private.account_active(u.id) and u.email is not null
and not exists(select 1 from marketplace_private.launch_security_settings where singleton and notifications_paused)
and not exists(select 1 from marketplace_private.email_suppressions s where s.email_hash=extensions.digest(lower(trim(u.email)),'sha256'))
and (case when q.event_type in ('new_enquiry','new_reply','wanted_response','wanted_reply') then coalesce(p.message_alerts,true) and q.created_at>=coalesce(p.message_after,'-infinity'::timestamptz)
when q.event_type='listing_expiry' then coalesce(p.expiry_alerts,true) and q.created_at>=coalesce(p.expiry_after,'-infinity'::timestamptz) else true end))
$$;
create function marketplace_private.get_email_preferences() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
if not marketplace_private.account_active(auth.uid()) then raise exception 'Admitted account required' using errcode='42501';end if;
return jsonb_build_object('message_alerts',coalesce((select message_alerts from marketplace_private.email_preferences where user_id=auth.uid()),true),'expiry_alerts',coalesce((select expiry_alerts from marketplace_private.email_preferences where user_id=auth.uid()),true));
end $$;
create function marketplace_private.set_email_preferences(messages boolean,expiry boolean) returns jsonb language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.account_active(auth.uid()) then raise exception 'Admitted account required' using errcode='42501';end if;
if messages is null or expiry is null then raise exception 'Invalid preference';end if;
insert into marketplace_private.email_preferences(user_id,message_alerts,expiry_alerts,message_after,expiry_after) values(auth.uid(),messages,expiry,case when messages then '-infinity'::timestamptz else clock_timestamp() end,case when expiry then '-infinity'::timestamptz else clock_timestamp() end)
on conflict(user_id) do update set message_alerts=excluded.message_alerts,expiry_alerts=excluded.expiry_alerts,message_after=case when email_preferences.message_alerts is distinct from excluded.message_alerts then clock_timestamp() else email_preferences.message_after end,expiry_after=case when email_preferences.expiry_alerts is distinct from excluded.expiry_alerts then clock_timestamp() else email_preferences.expiry_after end,updated_at=clock_timestamp();
return marketplace_private.get_email_preferences();
end $$;
create function marketplace.get_email_preferences() returns jsonb language sql stable security invoker set search_path='' as $$select marketplace_private.get_email_preferences()$$;
create function marketplace.set_email_preferences(messages boolean,expiry boolean) returns jsonb language sql security invoker set search_path='' as $$select marketplace_private.set_email_preferences(messages,expiry)$$;
revoke all on function marketplace_private.notification_eligible(uuid),marketplace_private.get_email_preferences(),marketplace_private.set_email_preferences(boolean,boolean),marketplace.get_email_preferences(),marketplace.set_email_preferences(boolean,boolean) from public,anon,authenticated;
grant execute on function marketplace_private.get_email_preferences(),marketplace_private.set_email_preferences(boolean,boolean),marketplace.get_email_preferences(),marketplace.set_email_preferences(boolean,boolean) to authenticated;
create or replace function marketplace_private.guard_notification_claim() returns trigger language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.notification_eligible(new.notification_id) then raise exception 'Notification unavailable or suppressed' using errcode='42501';end if;
select extensions.digest(lower(trim(u.email)),'sha256') into new.recipient_hash from marketplace_private.notification_outbox q join auth.users u on u.id=q.recipient_id where q.id=new.notification_id;
if new.recipient_hash is null then raise exception 'Recipient unavailable' using errcode='42501';end if;
return new;
end $$;
create or replace function marketplace_private.auto_pending(allowed_emails text[]) returns table(notification_id uuid) language sql security definer set search_path='' as $$
select q.id from marketplace_private.notification_outbox q join marketplace_private.notification_auto_settings s on s.singleton and s.enabled and q.created_at>=s.start_at join auth.users u on u.id=q.recipient_id
where cardinality(allowed_emails) between 1 and 2 and lower(u.email)=any(allowed_emails) and u.email_confirmed_at is not null and not u.is_anonymous and marketplace_private.notification_eligible(q.id)
and not exists(select 1 from marketplace_private.notification_test_delivery d where d.notification_id=q.id)
and (select count(*) from marketplace_private.notification_test_delivery d where d.claimed_at>now()-interval '24 hours')<5 order by q.created_at limit 3
$$;
create function marketplace_private.record_email_observation(provider text,outcome text) returns boolean language plpgsql security definer set search_path='' as $$
declare d marketplace_private.notification_test_delivery%rowtype;
begin
if outcome is null or outcome not in ('delivered','bounced','complained','failed','delayed','sent') then raise exception 'Invalid observation';end if;
select * into d from marketplace_private.notification_test_delivery where provider_id=provider and status='accepted' for update;
if not found then return false;end if;
if outcome in('bounced','complained') and d.recipient_hash is null then raise exception 'Legacy recipient address not verified; manual reconciliation required';end if;
if outcome in('bounced','complained') then insert into marketplace_private.email_suppressions(email_hash,reason) values(d.recipient_hash,outcome) on conflict(email_hash) do update set reason=case when email_suppressions.reason='complained' then 'complained' else excluded.reason end;end if;
insert into marketplace_private.email_delivery_observations(notification_id,provider_status) values(d.notification_id,outcome)
on conflict(notification_id) do update set provider_status=excluded.provider_status,observed_at=clock_timestamp()
where email_delivery_observations.provider_status not in('bounced','complained') and (email_delivery_observations.provider_status not in('delivered','failed') or excluded.provider_status in('bounced','complained'));
return true;
end $$;
revoke all on function marketplace_private.record_email_observation(text,text) from public,anon,authenticated;
grant execute on function marketplace_private.record_email_observation(text,text) to service_role;
create or replace function marketplace_private.notification_preview() returns table(id uuid,event_type text,recipient text,subject text,body text,created_at timestamptz,state text) language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Admin access required' using errcode='42501';end if;
return query select q.id,q.event_type,coalesce(p.company_name,p.display_name,'Verified account')::text,q.subject,q.body,q.created_at,
case when o.provider_status is not null then o.provider_status when d.status='claimed' and d.claimed_at<now()-interval '2 minutes' then 'review_required' when d.status is not null then d.status when not marketplace_private.notification_eligible(q.id) then 'suppressed' when s.enabled and q.created_at>=s.start_at then 'queued_test' else 'preview_only' end::text
from marketplace_private.notification_outbox q left join marketplace.profiles p on p.user_id=q.recipient_id left join marketplace_private.notification_test_delivery d on d.notification_id=q.id left join marketplace_private.email_delivery_observations o on o.notification_id=q.id cross join marketplace_private.notification_auto_settings s order by q.created_at desc limit 100;
end $$;
commit;