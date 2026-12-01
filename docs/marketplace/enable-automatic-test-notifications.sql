begin;
create or replace function marketplace_private.notification_preview() returns table(id uuid,event_type text,recipient text,subject text,body text,created_at timestamptz,state text) language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.is_admin() then raise exception 'Admin access required' using errcode='42501';end if;
 return query select q.id,q.event_type,coalesce(p.company_name,p.display_name,'Verified account')::text,q.subject,q.body,q.created_at,
 case when d.status='claimed' and d.claimed_at<now()-interval '2 minutes' then 'review_required' when d.status is not null then d.status when s.enabled and q.created_at>=s.start_at then 'queued_test' else 'preview_only' end::text
 from marketplace_private.notification_outbox q left join marketplace.profiles p on p.user_id=q.recipient_id left join marketplace_private.notification_test_delivery d on d.notification_id=q.id cross join marketplace_private.notification_auto_settings s order by q.created_at desc limit 100;
end $$;
update marketplace_private.notification_auto_settings set enabled=true,start_at=clock_timestamp() where singleton and not enabled;
commit;