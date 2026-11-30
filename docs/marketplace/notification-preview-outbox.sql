begin;
create table marketplace_private.notification_outbox(
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references auth.users(id) on delete cascade,
 event_type text not null check(event_type in ('new_enquiry','new_reply','listing_approved','listing_rejected','listing_removed','seller_approved','seller_suspended','listing_expiry')),
 event_key text not null unique,
 subject text not null,
 body text not null,
 created_at timestamptz not null default clock_timestamp(),
 state text not null default 'preview_only' check(state='preview_only')
);
alter table marketplace_private.notification_outbox enable row level security;
revoke all on marketplace_private.notification_outbox from public,anon,authenticated;
create index notification_outbox_recipient_idx on marketplace_private.notification_outbox(recipient_id,created_at desc);
create function marketplace_private.queue_notification(recipient uuid,kind text,event_id text,subject_line text,body_text text) returns void language sql security invoker set search_path='' as $$
 insert into marketplace_private.notification_outbox(recipient_id,event_type,event_key,subject,body)
 select u.id,kind,kind||':'||event_id,subject_line,body_text from auth.users u
 where u.id=recipient and u.email_confirmed_at is not null and not u.is_anonymous and u.email is not null
 on conflict(event_key) do nothing
$$;
create function marketplace_private.notify_enquiry() returns trigger language plpgsql security definer set search_path='' as $$
declare recipient uuid;
begin
 select seller_id into recipient from marketplace.listings where id=new.listing_id;
 if recipient is distinct from new.buyer_id then perform marketplace_private.queue_notification(recipient,'new_enquiry',new.id::text,'New marketplace enquiry','You have received a new enquiry on AO Marketplace. Sign in to Messages to view and reply.');end if;
 return new;
end $$;
create function marketplace_private.notify_reply() returns trigger language plpgsql security definer set search_path='' as $$
declare recipient uuid;
begin
 select case when new.sender_id=e.buyer_id then l.seller_id when new.sender_id=l.seller_id then e.buyer_id end into recipient from marketplace.enquiries e join marketplace.listings l on l.id=e.listing_id where e.id=new.enquiry_id;
 if recipient is not null and recipient<>new.sender_id then perform marketplace_private.queue_notification(recipient,'new_reply',new.id::text,'New marketplace reply','You have received a reply in your AO Marketplace conversation. Sign in to Messages to read it.');end if;
 return new;
end $$;
create function marketplace_private.notify_moderation() returns trigger language plpgsql security definer set search_path='' as $$
declare recipient uuid; kind text; subject_line text; body_text text;
begin
 if new.entity_type='listing' and new.action in ('approve','reject','remove') then
 select seller_id into recipient from marketplace.listings where id=new.entity_id;
 kind:=case new.action when 'approve' then 'listing_approved' when 'reject' then 'listing_rejected' else 'listing_removed' end;
 subject_line:=case new.action when 'approve' then 'Your marketplace advert is approved' when 'reject' then 'Your marketplace advert needs attention' else 'Your marketplace advert has been removed' end;
 body_text:='Sign in to My listings to check your advert status and any next steps.';
 elsif new.entity_type='seller' and new.action in ('approve','suspend') then
 recipient:=new.entity_id;kind:=case new.action when 'approve' then 'seller_approved' else 'seller_suspended' end;
 subject_line:=case new.action when 'approve' then 'Your marketplace seller profile is approved' else 'Your marketplace seller profile is suspended' end;
 body_text:='Sign in to AO Marketplace to check your seller status.';
 end if;
 if kind is not null then perform marketplace_private.queue_notification(recipient,kind,new.id::text,subject_line,body_text);end if;
 return new;
end $$;
create trigger enquiry_notification after insert on marketplace.enquiries for each row execute function marketplace_private.notify_enquiry();
create trigger reply_notification after insert on marketplace.enquiry_replies for each row execute function marketplace_private.notify_reply();
create trigger moderation_notification after insert on marketplace.moderation_log for each row execute function marketplace_private.notify_moderation();
revoke all on function marketplace_private.queue_notification(uuid,text,text,text,text),marketplace_private.notify_enquiry(),marketplace_private.notify_reply(),marketplace_private.notify_moderation() from public,anon,authenticated;
create function marketplace_private.preview_expiry_notifications() returns integer language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 if not marketplace_private.is_admin() then raise exception 'Admin access required' using errcode='42501';end if;
 insert into marketplace_private.notification_outbox(recipient_id,event_type,event_key,subject,body)
 select l.seller_id,'listing_expiry','listing_expiry:'||l.id::text||':'||extract(epoch from l.expires_at)::text,'Your marketplace advert expires soon','An AO Marketplace advert expires within seven days. Sign in to My listings to check your advert.'
 from marketplace.listings l join auth.users u on u.id=l.seller_id
 where l.status='published' and l.expires_at>now() and l.expires_at<=now()+interval '7 days'
 and marketplace_private.seller_is_approved(l.seller_id) and u.email_confirmed_at is not null and not u.is_anonymous and u.email is not null
 on conflict(event_key) do nothing;
 get diagnostics n=row_count;return n;
end $$;
create function marketplace_private.notification_preview() returns table(id uuid,event_type text,recipient text,subject text,body text,created_at timestamptz,state text) language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.is_admin() then raise exception 'Admin access required' using errcode='42501';end if;
 return query select q.id,q.event_type,coalesce(p.company_name,p.display_name,'Verified account')::text,q.subject,q.body,q.created_at,q.state from marketplace_private.notification_outbox q left join marketplace.profiles p on p.user_id=q.recipient_id order by q.created_at desc limit 100;
end $$;
revoke all on function marketplace_private.preview_expiry_notifications(),marketplace_private.notification_preview() from public,anon,authenticated;
grant execute on function marketplace_private.preview_expiry_notifications(),marketplace_private.notification_preview() to authenticated;
create function marketplace.admin_preview_expiry() returns integer language sql security invoker set search_path='' as $$select marketplace_private.preview_expiry_notifications()$$;
create function marketplace.admin_notification_preview() returns table(id uuid,event_type text,recipient text,subject text,body text,created_at timestamptz,state text) language sql security invoker set search_path='' as $$select * from marketplace_private.notification_preview()$$;
revoke all on function marketplace.admin_preview_expiry(),marketplace.admin_notification_preview() from public,anon,authenticated;
grant execute on function marketplace.admin_preview_expiry(),marketplace.admin_notification_preview() to authenticated;
commit;