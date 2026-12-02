begin;
create table marketplace_private.health_findings(check_key text primary key,severity text not null check(severity in('warning','critical')),detail text not null,affected bigint not null check(affected>=0),first_seen timestamptz not null,last_seen timestamptz not null,resolved_at timestamptz,acknowledged_at timestamptz,acknowledged_by uuid references auth.users(id) on delete set null,acknowledgement text);
create table marketplace_private.health_run(singleton boolean primary key default true check(singleton),last_completed timestamptz not null);
alter table marketplace_private.health_findings enable row level security;
alter table marketplace_private.health_run enable row level security;
revoke all on marketplace_private.health_findings,marketplace_private.health_run from public,anon,authenticated;
create function marketplace_private.health_checks() returns table(check_key text,severity text,detail text,affected bigint) language sql stable security definer set search_path='' as $$
select 'admin_mfa','critical','Mandatory administrator MFA is disabled',1::bigint where not exists(select 1 from marketplace_private.launch_security_settings where singleton and admin_mfa_required)
union all select 'admin_factor','critical','Administrator has no verified authenticator',count(*) from marketplace_private.admin_members a where not exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified') having count(*)>0
union all select 'messaging_paused','warning','Messaging emergency switch is paused',1::bigint where exists(select 1 from marketplace_private.launch_security_settings where singleton and messaging_paused)
union all select 'notifications_paused','warning','Notification emergency switch is paused',1::bigint where exists(select 1 from marketplace_private.launch_security_settings where singleton and notifications_paused)
union all select 'email_worker_disabled','warning','Automatic test notifications are disabled',1::bigint where not exists(select 1 from marketplace_private.notification_auto_settings where singleton and enabled)
union all select 'stalled_upload','warning','Photo upload reservations older than 5 minutes; reconcile before unlocking',count(*) from marketplace_private.photo_upload_attempts where status='in_progress' and started_at<now()-interval '5 minutes' having count(*)>0
union all select 'email_review','warning','Failed, uncertain, or stale claimed notifications require review',count(*) from marketplace_private.notification_test_delivery where status in('failed','uncertain') or (status='claimed' and claimed_at<now()-interval '2 minutes') having count(*)>0
union all select 'email_provider_problem','warning','Provider delivery failures, bounces or complaints in last 7 days',count(*) from marketplace_private.email_delivery_observations where provider_status in('bounced','complained','failed') and observed_at>now()-interval '7 days' having count(*)>0
union all select 'email_cap','warning','Internal email attempt limit reached (5 in 24 hours)',count(*) from marketplace_private.notification_test_delivery where claimed_at>now()-interval '24 hours' having count(*)>=5
union all select 'email_backlog','warning','Eligible unclaimed notification events older than 30 minutes; review test allowlist and quota',count(*) from marketplace_private.notification_outbox q join marketplace_private.notification_auto_settings s on s.singleton and s.enabled and q.created_at>=s.start_at where q.created_at<now()-interval '30 minutes' and marketplace_private.notification_eligible(q.id) and not exists(select 1 from marketplace_private.notification_test_delivery d where d.notification_id=q.id) having count(*)>0
union all select 'old_reports','warning','Open or reviewing safety reports older than 48 hours (calendar time)',count(*) from marketplace_private.safety_reports where status in('open','reviewing') and created_at<now()-interval '48 hours' having count(*)>0
union all select 'notification_cron','critical','Notification scheduler disabled, failed or no success within 15 minutes',1::bigint where not exists(select 1 from cron.job j where j.jobname='ao-marketplace-notifications' and j.active and exists(select 1 from cron.job_run_details r where r.jobid=j.jobid and r.status='succeeded' and r.end_time>now()-interval '15 minutes') and coalesce((select r.status from cron.job_run_details r where r.jobid=j.jobid and r.end_time is not null order by r.runid desc limit 1),'missing')='succeeded')
union all select 'expiry_cron','critical','Expiry scheduler disabled, failed or no success within 26 hours',1::bigint where not exists(select 1 from cron.job j where j.jobname='ao-marketplace-expiry' and j.active and exists(select 1 from cron.job_run_details r where r.jobid=j.jobid and r.status='succeeded' and r.end_time>now()-interval '26 hours') and coalesce((select r.status from cron.job_run_details r where r.jobid=j.jobid and r.end_time is not null order by r.runid desc limit 1),'missing')='succeeded')
$$;
create function marketplace_private.capture_health() returns void language plpgsql security definer set search_path='' as $$
declare stamp timestamptz:=clock_timestamp();
begin
perform pg_advisory_xact_lock(912682);
insert into marketplace_private.health_findings(check_key,severity,detail,affected,first_seen,last_seen)
select c.check_key,c.severity,c.detail,c.affected,stamp,stamp from marketplace_private.health_checks() c
on conflict(check_key) do update set severity=excluded.severity,detail=excluded.detail,affected=excluded.affected,first_seen=case when health_findings.resolved_at is not null then stamp else health_findings.first_seen end,last_seen=stamp,resolved_at=null,acknowledged_at=case when health_findings.resolved_at is not null then null else health_findings.acknowledged_at end,acknowledged_by=case when health_findings.resolved_at is not null then null else health_findings.acknowledged_by end,acknowledgement=case when health_findings.resolved_at is not null then null else health_findings.acknowledgement end;
update marketplace_private.health_findings set resolved_at=stamp where resolved_at is null and last_seen<>stamp;
insert into marketplace_private.health_run(singleton,last_completed) values(true,stamp) on conflict(singleton) do update set last_completed=excluded.last_completed;
end $$;
create function marketplace_private.admin_health() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
return jsonb_build_object('checked_at',now(),'last_capture',(select last_completed from marketplace_private.health_run where singleton),'live_findings',coalesce((select jsonb_agg(to_jsonb(c) order by c.severity,c.check_key) from marketplace_private.health_checks() c),'[]'::jsonb),'recorded_findings',coalesce((select jsonb_agg(jsonb_build_object('key',f.check_key,'severity',f.severity,'detail',f.detail,'affected',f.affected,'first_seen',f.first_seen,'last_seen',f.last_seen,'resolved_at',f.resolved_at,'acknowledged_at',f.acknowledged_at,'acknowledgement',f.acknowledgement) order by f.resolved_at nulls first,f.check_key) from marketplace_private.health_findings f),'[]'::jsonb),'counts',jsonb_build_object('accounts',(select count(*) from marketplace_private.preview_members),'published_listings',(select count(*) from marketplace.listings where status='published' and expires_at>now()),'open_reports',(select count(*) from marketplace_private.safety_reports where status in('open','reviewing')),'email_attempts_24h',(select count(*) from marketplace_private.notification_test_delivery where claimed_at>now()-interval '24 hours'),'confirmed_deliveries',(select count(*) from marketplace_private.email_delivery_observations where provider_status='delivered'),'storage_objects',(select count(*) from storage.objects where bucket_id='ao-listing-photos'),'storage_bytes',(select coalesce(sum(case when metadata->>'size' ~ '^[0-9]+$' then (metadata->>'size')::bigint else 0 end),0) from storage.objects where bucket_id='ao-listing-photos')));
end $$;
create function marketplace_private.acknowledge_health(key_id text,reason text) returns void language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
if reason is null or char_length(trim(reason)) not between 1 and 500 then raise exception 'Enter review note';end if;
update marketplace_private.health_findings set acknowledged_at=clock_timestamp(),acknowledged_by=auth.uid(),acknowledgement=trim(reason) where check_key=key_id and resolved_at is null;
if not found then raise exception 'Active finding unavailable';end if;
insert into marketplace_private.security_events(actor_id,event_type,detail) values(auth.uid(),'health_acknowledged',key_id||': '||trim(reason));
end $$;
create function marketplace.admin_health() returns jsonb language sql stable security invoker set search_path='' as $$select marketplace_private.admin_health()$$;
create function marketplace.acknowledge_health(key_id text,reason text) returns void language sql security invoker set search_path='' as $$select marketplace_private.acknowledge_health(key_id,reason)$$;
revoke all on function marketplace_private.health_checks(),marketplace_private.capture_health(),marketplace_private.admin_health(),marketplace_private.acknowledge_health(text,text),marketplace.admin_health(),marketplace.acknowledge_health(text,text) from public,anon,authenticated;
grant execute on function marketplace_private.admin_health(),marketplace_private.acknowledge_health(text,text),marketplace.admin_health(),marketplace.acknowledge_health(text,text) to authenticated;
select marketplace_private.capture_health();
select cron.schedule('ao-marketplace-health','*/15 * * * *','select marketplace_private.capture_health()');
commit;