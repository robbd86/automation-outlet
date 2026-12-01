begin;
alter table marketplace.wanted_parts add column manufacturer text not null default 'Unspecified' check(char_length(trim(manufacturer)) between 1 and 80),add column condition text not null default 'Any condition' check(condition in ('Any condition','New sealed','New boxed','New surplus','Refurbished','Used tested','Used untested')),add column description text not null default '' check(char_length(description)<=2000),add column required_by date,add column updated_at timestamptz not null default clock_timestamp();
revoke all on marketplace.wanted_parts from public,anon,authenticated;
grant select on marketplace.wanted_parts to authenticated;
create policy wanted_approved_browse on marketplace.wanted_parts for select to authenticated using(status='published' and expires_at>now() and marketplace_private.verified_user());
create policy wanted_admin_read on marketplace.wanted_parts for select to authenticated using((select marketplace_private.is_admin()));
create index wanted_status_expiry_idx on marketplace.wanted_parts(status,expires_at);
create index wanted_buyer_idx on marketplace.wanted_parts(buyer_id,created_at);
create table marketplace.wanted_threads(id uuid primary key default gen_random_uuid(),wanted_id uuid not null references marketplace.wanted_parts(id) on delete cascade,buyer_id uuid not null references auth.users(id) on delete cascade,supplier_id uuid not null references auth.users(id) on delete cascade,part_label text not null,created_at timestamptz not null default clock_timestamp(),unique(wanted_id,supplier_id),check(buyer_id<>supplier_id));
create table marketplace.wanted_messages(id uuid primary key default gen_random_uuid(),thread_id uuid not null references marketplace.wanted_threads(id) on delete cascade,sender_id uuid not null references auth.users(id) on delete cascade,body text not null check(char_length(trim(body)) between 1 and 1000),created_at timestamptz not null default clock_timestamp());
create index wanted_thread_buyer_idx on marketplace.wanted_threads(buyer_id);
create index wanted_thread_supplier_idx on marketplace.wanted_threads(supplier_id);
create index wanted_messages_thread_idx on marketplace.wanted_messages(thread_id,created_at);
create index wanted_messages_sender_idx on marketplace.wanted_messages(sender_id,created_at);
alter table marketplace.wanted_threads enable row level security;
alter table marketplace.wanted_messages enable row level security;
revoke all on marketplace.wanted_threads,marketplace.wanted_messages from public,anon,authenticated;
grant select on marketplace.wanted_threads,marketplace.wanted_messages to authenticated;
create policy wanted_thread_participants on marketplace.wanted_threads for select to authenticated using((select marketplace_private.verified_user()) and (select auth.uid()) in(buyer_id,supplier_id));
create policy wanted_message_participants on marketplace.wanted_messages for select to authenticated using(exists(select 1 from marketplace.wanted_threads t where t.id=thread_id and (select auth.uid()) in(t.buyer_id,t.supplier_id)));
alter table marketplace_private.notification_outbox drop constraint notification_outbox_event_type_check;
alter table marketplace_private.notification_outbox add constraint notification_outbox_event_type_check check(event_type in ('new_enquiry','new_reply','listing_approved','listing_rejected','listing_removed','seller_approved','seller_suspended','listing_expiry','wanted_approved','wanted_rejected','wanted_removed','wanted_response','wanted_reply'));
create function marketplace_private.submit_wanted(maker text,part text,qty integer,acceptable text,urgency_label text,budget integer,need_by date,details text) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); result uuid;
begin
 if uid is null or not marketplace_private.verified_user() or not exists(select 1 from marketplace.profiles where user_id=uid) then raise exception 'Verified account and profile required' using errcode='42501';end if;
 if need_by is not null and need_by<current_date then raise exception 'Required date cannot be in the past';end if;
 if qty is null or qty not between 1 and 10000 or (budget is not null and budget not between 1 and 100000000) then raise exception 'Invalid quantity or budget';end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,71));
 if (select count(*) from marketplace.wanted_parts where buyer_id=uid and created_at>now()-interval '24 hours')>=5 then raise exception 'Daily request limit reached';end if;
 insert into marketplace.wanted_parts(buyer_id,manufacturer,part_number,quantity,condition,urgency,budget_pence,required_by,description,status) values(uid,trim(maker),trim(part),qty,acceptable,urgency_label,budget,need_by,trim(coalesce(details,'')),'pending') returning id into result;
 return result;
end $$;
create function marketplace_private.moderate_wanted(target uuid,action text,expected_updated_at timestamptz,reason text) returns void language plpgsql security definer set search_path='' as $$
declare w marketplace.wanted_parts%rowtype; event text; subject_line text; logid bigint;
begin
 if not marketplace_private.is_admin() then raise exception 'Administrator access required' using errcode='42501';end if;
 if action not in ('approve','reject','remove') or action is null then raise exception 'Invalid action';end if;
 if action<>'approve' and (reason is null or char_length(trim(reason)) not between 1 and 500) then raise exception 'Reason required';end if;
 select * into w from marketplace.wanted_parts where id=target for update;
 if not found or w.updated_at is distinct from expected_updated_at then raise exception 'Request changed; refresh';end if;
 if action in ('approve','reject') and w.status<>'pending' or action='remove' and w.status<>'published' then raise exception 'Invalid status';end if;
 if action='approve' and w.required_by is not null and w.required_by<current_date then raise exception 'Required date already passed';end if;
 update marketplace.wanted_parts set status=case action when 'approve' then 'published' when 'reject' then 'rejected' else 'closed' end,expires_at=case when action='approve' then least(now()+interval '30 days',coalesce((w.required_by+1)::timestamp at time zone 'Europe/London',now()+interval '30 days')) else null end,updated_at=clock_timestamp() where id=target;
 insert into marketplace.moderation_log(actor_id,entity_type,entity_id,action,reason) values(auth.uid(),'wanted',target,action,left(trim(reason),500)) returning id into logid;
 event:=case action when 'approve' then 'wanted_approved' when 'reject' then 'wanted_rejected' else 'wanted_removed' end;
 subject_line:=case action when 'approve' then 'Your wanted-parts request is approved' when 'reject' then 'Your wanted-parts request needs attention' else 'Your wanted-parts request has been removed' end;
 perform marketplace_private.queue_notification(w.buyer_id,event,logid::text,subject_line,'Sign in to AO Marketplace and open Wanted parts to check your request.');
end $$;
create function marketplace_private.close_wanted(target uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.verified_user() then raise exception 'Verified account required' using errcode='42501';end if;
 update marketplace.wanted_parts set status='closed',expires_at=null,updated_at=clock_timestamp() where id=target and buyer_id=auth.uid() and status in ('draft','pending','published','rejected');
 if not found then raise exception 'Request unavailable' using errcode='42501';end if;
end $$;
create function marketplace_private.respond_wanted(target uuid,message text) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); w marketplace.wanted_parts%rowtype; tid uuid; mid uuid;
begin
 if uid is null or not marketplace_private.verified_user() or not marketplace_private.seller_is_approved(uid) then raise exception 'Approved supplier account required' using errcode='42501';end if;
 if message is null or char_length(trim(message)) not between 1 and 1000 then raise exception 'Message must contain 1-1000 characters';end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,72));
 select * into w from marketplace.wanted_parts where id=target for share;
 if not found or w.status<>'published' or w.expires_at is null or w.expires_at<=now() or w.buyer_id=uid then raise exception 'Request unavailable';end if;
 if (select count(*) from marketplace.wanted_threads where supplier_id=uid and created_at>now()-interval '1 hour')>=5 then raise exception 'Hourly response limit reached';end if;
 insert into marketplace.wanted_threads(wanted_id,buyer_id,supplier_id,part_label) values(target,w.buyer_id,uid,w.manufacturer||' '||w.part_number) on conflict(wanted_id,supplier_id) do nothing returning id into tid;
 if tid is null then raise exception 'You already have a conversation for this request';end if;
 insert into marketplace.wanted_messages(thread_id,sender_id,body) values(tid,uid,trim(message)) returning id into mid;
 perform marketplace_private.queue_notification(w.buyer_id,'wanted_response',mid::text,'Supplier response to your wanted-parts request','A supplier has responded. Sign in to AO Marketplace and open Wanted parts to read the message.');
 return tid;
end $$;
create function marketplace_private.reply_wanted(target uuid,message text) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); t marketplace.wanted_threads%rowtype; mid uuid; recipient uuid;
begin
 if uid is null or not marketplace_private.verified_user() then raise exception 'Verified account required' using errcode='42501';end if;
 select * into t from marketplace.wanted_threads where id=target and uid in(buyer_id,supplier_id);
 if not found then raise exception 'Conversation unavailable' using errcode='42501';end if;
 if uid=t.supplier_id and not marketplace_private.seller_is_approved(uid) then raise exception 'Approved supplier required' using errcode='42501';end if;
 if message is null or char_length(trim(message)) not between 1 and 1000 then raise exception 'Message must contain 1-1000 characters';end if;
 perform pg_advisory_xact_lock(hashtextextended(uid::text,72));
 if (select count(*) from marketplace.wanted_messages where sender_id=uid and created_at>now()-interval '1 hour')>=20 then raise exception 'Hourly reply limit reached';end if;
 insert into marketplace.wanted_messages(thread_id,sender_id,body) values(target,uid,trim(message)) returning id into mid;
 recipient:=case when uid=t.buyer_id then t.supplier_id else t.buyer_id end;
 perform marketplace_private.queue_notification(recipient,'wanted_reply',mid::text,'New wanted-parts conversation reply','A reply has arrived. Sign in to AO Marketplace and open Wanted parts to read it.');
 return mid;
end $$;
create function marketplace.submit_wanted(maker text,part text,qty integer,acceptable text,urgency_label text,budget integer,need_by date,details text) returns uuid language sql security invoker set search_path='' as $$select marketplace_private.submit_wanted(maker,part,qty,acceptable,urgency_label,budget,need_by,details)$$;
create function marketplace.moderate_wanted(target uuid,action text,expected_updated_at timestamptz,reason text) returns void language sql security invoker set search_path='' as $$select marketplace_private.moderate_wanted(target,action,expected_updated_at,reason)$$;
create function marketplace.close_wanted(target uuid) returns void language sql security invoker set search_path='' as $$select marketplace_private.close_wanted(target)$$;
create function marketplace.respond_wanted(target uuid,message text) returns uuid language sql security invoker set search_path='' as $$select marketplace_private.respond_wanted(target,message)$$;
create function marketplace.reply_wanted(target uuid,message text) returns uuid language sql security invoker set search_path='' as $$select marketplace_private.reply_wanted(target,message)$$;
revoke all on function marketplace_private.submit_wanted(text,text,integer,text,text,integer,date,text),marketplace_private.moderate_wanted(uuid,text,timestamptz,text),marketplace_private.close_wanted(uuid),marketplace_private.respond_wanted(uuid,text),marketplace_private.reply_wanted(uuid,text),marketplace.submit_wanted(text,text,integer,text,text,integer,date,text),marketplace.moderate_wanted(uuid,text,timestamptz,text),marketplace.close_wanted(uuid),marketplace.respond_wanted(uuid,text),marketplace.reply_wanted(uuid,text) from public,anon,authenticated;
grant execute on function marketplace_private.submit_wanted(text,text,integer,text,text,integer,date,text),marketplace_private.moderate_wanted(uuid,text,timestamptz,text),marketplace_private.close_wanted(uuid),marketplace_private.respond_wanted(uuid,text),marketplace_private.reply_wanted(uuid,text),marketplace.submit_wanted(text,text,integer,text,text,integer,date,text),marketplace.moderate_wanted(uuid,text,timestamptz,text),marketplace.close_wanted(uuid),marketplace.respond_wanted(uuid,text),marketplace.reply_wanted(uuid,text) to authenticated;
commit;