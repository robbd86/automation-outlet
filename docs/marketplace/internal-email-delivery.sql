begin;
create table marketplace_private.notification_test_delivery(
 notification_id uuid primary key references marketplace_private.notification_outbox(id) on delete cascade,
 claimed_at timestamptz not null default clock_timestamp(),
 finished_at timestamptz,
 status text not null default 'claimed' check(status in ('claimed','accepted','failed','uncertain')),
 provider_id text
);
alter table marketplace_private.notification_test_delivery enable row level security;
revoke all on marketplace_private.notification_test_delivery from public,anon,authenticated;
create function marketplace_private.claim_notification_test(target uuid,allowed_emails text[]) returns table(recipient_email text,subject_line text,body_text text) language plpgsql security definer set search_path='' as $$
declare addr text; sub text; msg text; n integer;
begin
 if current_setting('request.jwt.claim.role',true) is distinct from 'service_role' and coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Service access required' using errcode='42501';end if;
 if coalesce(cardinality(allowed_emails),0) not between 1 and 2 then raise exception 'Test recipients must be configured';end if;
 perform pg_advisory_xact_lock(526174);
 if (select count(*) from marketplace_private.notification_test_delivery where claimed_at>now()-interval '24 hours')>=5 then raise exception 'Daily test limit reached';end if;
 select u.email,q.subject,q.body into addr,sub,msg from marketplace_private.notification_outbox q join auth.users u on u.id=q.recipient_id
 where q.id=target and q.state='preview_only' and u.email_confirmed_at is not null and not u.is_anonymous and lower(u.email)=any(allowed_emails);
 if not found then raise exception 'Notification not eligible for internal testing';end if;
 insert into marketplace_private.notification_test_delivery(notification_id) values(target) on conflict do nothing;
 get diagnostics n=row_count;if n<>1 then raise exception 'Test delivery already attempted';end if;
 return query select addr,'[AO TEST] '||sub,msg;
end $$;
create function marketplace_private.finish_notification_test(target uuid,result_status text,provider text) returns void language plpgsql security definer set search_path='' as $$
begin
 if current_setting('request.jwt.claim.role',true) is distinct from 'service_role' and coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Service access required' using errcode='42501';end if;
 if result_status not in ('accepted','failed','uncertain') then raise exception 'Invalid result';end if;
 update marketplace_private.notification_test_delivery set status=result_status,provider_id=case when result_status='accepted' then left(provider,100) else null end,finished_at=clock_timestamp() where notification_id=target and status='claimed';
 if not found then raise exception 'No pending claim';end if;
end $$;
revoke all on function marketplace_private.claim_notification_test(uuid,text[]),marketplace_private.finish_notification_test(uuid,text,text) from public,anon,authenticated;
grant usage on schema marketplace_private to service_role;
grant execute on function marketplace_private.claim_notification_test(uuid,text[]),marketplace_private.finish_notification_test(uuid,text,text) to service_role;
create function marketplace.claim_notification_test(target uuid,allowed_emails text[]) returns table(recipient_email text,subject_line text,body_text text) language sql security invoker set search_path='' as $$select * from marketplace_private.claim_notification_test(target,allowed_emails)$$;
create function marketplace.finish_notification_test(target uuid,result_status text,provider text) returns void language sql security invoker set search_path='' as $$select marketplace_private.finish_notification_test(target,result_status,provider)$$;
revoke all on function marketplace.claim_notification_test(uuid,text[]),marketplace.finish_notification_test(uuid,text,text) from public,anon,authenticated;
grant usage on schema marketplace to service_role;
grant execute on function marketplace.claim_notification_test(uuid,text[]),marketplace.finish_notification_test(uuid,text,text) to service_role;
commit;