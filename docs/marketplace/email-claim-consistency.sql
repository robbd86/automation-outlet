begin;
create unique index ao_unique_email_provider_id on marketplace_private.notification_test_delivery(provider_id) where provider_id is not null;
create or replace function marketplace_private.claim_notification_test(target uuid, allowed_emails text[]) returns table(recipient_email text, subject_line text, body_text text) language plpgsql security definer set search_path='' as $$
declare addr text;sub text;msg text;n integer;
begin
if current_setting('request.jwt.claim.role',true) is distinct from 'service_role' and coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Service access required' using errcode='42501';end if;
if coalesce(cardinality(allowed_emails),0) not between 1 and 2 then raise exception 'Test recipients must be configured';end if;
perform pg_advisory_xact_lock(526174);
if (select count(*) from marketplace_private.notification_test_delivery where claimed_at>now()-interval '24 hours')>=5 then raise exception 'Daily test limit reached';end if;
select u.email,q.subject,q.body into addr,sub,msg from marketplace_private.notification_outbox q join auth.users u on u.id=q.recipient_id where q.id=target and q.state='preview_only' and u.email_confirmed_at is not null and not u.is_anonymous and lower(u.email)=any(allowed_emails) for share of u;
if not found then raise exception 'Notification not eligible for internal testing';end if;
insert into marketplace_private.notification_test_delivery(notification_id) values(target) on conflict do nothing;
get diagnostics n=row_count;if n<>1 then raise exception 'Test delivery already attempted';end if;
return query select addr,'[AO TEST] '||sub,msg;
end $$;
create or replace function marketplace_private.run_notification_schedule() returns bigint language plpgsql security definer set search_path='' as $$
declare request_id bigint;
begin
if not exists(select 1 from marketplace_private.notification_auto_settings where singleton and enabled) or exists(select 1 from marketplace_private.launch_security_settings where singleton and notifications_paused) then return null;end if;
if not exists(select 1 from marketplace_private.notification_outbox q join marketplace_private.notification_auto_settings s on s.singleton and q.created_at>=s.start_at where marketplace_private.notification_eligible(q.id) and not exists(select 1 from marketplace_private.notification_test_delivery d where d.notification_id=q.id)) then return null;end if;
if (select count(*) from marketplace_private.notification_test_delivery where claimed_at>now()-interval '24 hours')>=5 then return null;end if;
select net.http_post(url:='https://hsitmryzukpldqenfhcu.supabase.co/functions/v1/ao-notification-auto',headers:=jsonb_build_object('Content-Type','application/json','x-ao-scheduler-token',(select decrypted_secret from vault.decrypted_secrets where name='ao_marketplace_cron_token')),body:='{}'::jsonb,timeout_milliseconds:=45000) into request_id;
return request_id;
end $$;
commit;