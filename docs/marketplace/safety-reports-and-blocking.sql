begin;
create table marketplace_private.safety_reports(id uuid primary key default gen_random_uuid(),reporter_id uuid not null references auth.users(id) on delete cascade,kind text not null check(kind in ('listing','wanted','enquiry','wanted_thread')),target_id uuid not null,reported_user uuid not null references auth.users(id) on delete cascade,reason text not null check(reason in ('Suspected fraud','Counterfeit or stolen goods','Unsafe or prohibited equipment','Harassment or abuse','Misleading information','Other')),details text not null check(char_length(trim(details)) between 1 and 1500),status text not null default 'open' check(status in ('open','reviewing','resolved','dismissed')),created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),reviewed_by uuid references auth.users(id),resolution text,unique(reporter_id,kind,target_id));
create table marketplace_private.user_blocks(blocker_id uuid not null references auth.users(id) on delete cascade,blocked_id uuid not null references auth.users(id) on delete cascade,created_at timestamptz not null default now(),primary key(blocker_id,blocked_id),check(blocker_id<>blocked_id));
alter table marketplace_private.safety_reports enable row level security;
alter table marketplace_private.user_blocks enable row level security;
revoke all on marketplace_private.safety_reports,marketplace_private.user_blocks from public,anon,authenticated;
create index safety_reports_status_idx on marketplace_private.safety_reports(status,created_at);
create index user_blocks_blocked_idx on marketplace_private.user_blocks(blocked_id);
create function marketplace_private.safety_target(kind text,target uuid) returns uuid language plpgsql stable security definer set search_path='' as $$
declare uid uuid:=auth.uid();other uuid;
begin
 if uid is null or not marketplace_private.verified_user() then raise exception 'Verified account required' using errcode='42501';end if;
 if kind='listing' then select seller_id into other from marketplace.listings l where l.id=target and l.status='published' and l.expires_at>now() and marketplace_private.seller_is_approved(l.seller_id);
 elsif kind='wanted' then select buyer_id into other from marketplace.wanted_parts w where w.id=target and w.status='published' and w.expires_at>now();
 elsif kind='enquiry' then select case when e.buyer_id=uid then l.seller_id else e.buyer_id end into other from marketplace.enquiries e join marketplace.listings l on l.id=e.listing_id where e.id=target and uid in(e.buyer_id,l.seller_id);
 elsif kind='wanted_thread' then select case when t.buyer_id=uid then t.supplier_id else t.buyer_id end into other from marketplace.wanted_threads t where t.id=target and uid in(t.buyer_id,t.supplier_id);
 end if;
 if other is null or other=uid then raise exception 'Report target unavailable' using errcode='42501';end if;return other;
end $$;
create function marketplace_private.submit_safety_report(kind text,target uuid,reason text,details text) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();other uuid;rid uuid;
begin
 other:=marketplace_private.safety_target(kind,target);
 perform pg_advisory_xact_lock(hashtextextended(uid::text,91));
 if (select count(*) from marketplace_private.safety_reports where reporter_id=uid and created_at>now()-interval '24 hours')>=5 then raise exception 'Daily report limit reached';end if;
 insert into marketplace_private.safety_reports(reporter_id,kind,target_id,reported_user,reason,details) values(uid,kind,target,other,reason,trim(details)) returning id into rid;
 return rid;
exception when unique_violation then raise exception 'You have already reported this item';
end $$;
create function marketplace_private.set_conversation_block(kind text,target uuid,blocked boolean) returns void language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();other uuid;
begin
 if kind not in('enquiry','wanted_thread') or blocked is null then raise exception 'Invalid conversation';end if;
 other:=marketplace_private.safety_target(kind,target);
 if blocked then insert into marketplace_private.user_blocks(blocker_id,blocked_id) values(uid,other) on conflict do nothing;
 else delete from marketplace_private.user_blocks where blocker_id=uid and blocked_id=other;end if;
end $$;
create function marketplace_private.conversation_block_status(kind text,target uuid) returns boolean language plpgsql stable security definer set search_path='' as $$
declare other uuid;
begin
 if kind not in('enquiry','wanted_thread') then raise exception 'Invalid conversation';end if;
 other:=marketplace_private.safety_target(kind,target);return exists(select 1 from marketplace_private.user_blocks where blocker_id=auth.uid() and blocked_id=other);
end $$;
create function marketplace_private.guard_blocked_contact() returns trigger language plpgsql security definer set search_path='' as $$
declare a uuid;b uuid;
begin
 if tg_table_name='enquiries' then a:=new.buyer_id;select seller_id into b from marketplace.listings where id=new.listing_id;
 elsif tg_table_name='enquiry_replies' then select e.buyer_id,l.seller_id into a,b from marketplace.enquiries e join marketplace.listings l on l.id=e.listing_id where e.id=new.enquiry_id;
 elsif tg_table_name='wanted_threads' then a:=new.buyer_id;b:=new.supplier_id;
 elsif tg_table_name='wanted_messages' then select buyer_id,supplier_id into a,b from marketplace.wanted_threads where id=new.thread_id;
 end if;
 if exists(select 1 from marketplace_private.user_blocks where (blocker_id=a and blocked_id=b) or (blocker_id=b and blocked_id=a)) then raise exception 'Contact unavailable' using errcode='42501';end if;
 return new;
end $$;
create trigger safety_block_enquiry before insert on marketplace.enquiries for each row execute function marketplace_private.guard_blocked_contact();
create trigger safety_block_reply before insert on marketplace.enquiry_replies for each row execute function marketplace_private.guard_blocked_contact();
create trigger safety_block_wanted_thread before insert on marketplace.wanted_threads for each row execute function marketplace_private.guard_blocked_contact();
create trigger safety_block_wanted_message before insert on marketplace.wanted_messages for each row execute function marketplace_private.guard_blocked_contact();
create function marketplace_private.my_safety_reports() returns table(id uuid,kind text,target_id uuid,reason text,status text,created_at timestamptz,updated_at timestamptz) language sql stable security definer set search_path='' as $$select r.id,r.kind,r.target_id,r.reason,r.status,r.created_at,r.updated_at from marketplace_private.safety_reports r where r.reporter_id=auth.uid() and marketplace_private.verified_user() order by r.created_at desc limit 100$$;
create function marketplace_private.admin_safety_reports() returns table(id uuid,kind text,target_id uuid,reported_user uuid,reporter_id uuid,reason text,details text,status text,created_at timestamptz,updated_at timestamptz,resolution text) language plpgsql stable security definer set search_path='' as $$
begin if not marketplace_private.is_admin() then raise exception 'Admin access required' using errcode='42501';end if;
return query select r.id,r.kind,r.target_id,r.reported_user,r.reporter_id,r.reason,r.details,r.status,r.created_at,r.updated_at,r.resolution from marketplace_private.safety_reports r order by case r.status when 'open' then 0 when 'reviewing' then 1 else 2 end,r.created_at desc limit 200;end $$;
create function marketplace_private.review_safety_report(target uuid,revision timestamptz,outcome text,note text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.is_admin() then raise exception 'Admin access required' using errcode='42501';end if;
 if outcome is null or outcome not in('reviewing','resolved','dismissed') or note is null or char_length(trim(note)) not between 1 and 1000 then raise exception 'Choose outcome and enter a review note';end if;
 update marketplace_private.safety_reports set status=outcome,resolution=trim(note),reviewed_by=auth.uid(),updated_at=clock_timestamp() where id=target and updated_at=revision and status in('open','reviewing');
 if not found then raise exception 'Report changed or already closed; refresh';end if;
end $$;
create function marketplace.submit_safety_report(kind text,target uuid,reason text,details text) returns uuid language sql security invoker set search_path='' as $$select marketplace_private.submit_safety_report(kind,target,reason,details)$$;
create function marketplace.set_conversation_block(kind text,target uuid,blocked boolean) returns void language sql security invoker set search_path='' as $$select marketplace_private.set_conversation_block(kind,target,blocked)$$;
create function marketplace.conversation_block_status(kind text,target uuid) returns boolean language sql stable security invoker set search_path='' as $$select marketplace_private.conversation_block_status(kind,target)$$;
create function marketplace.my_safety_reports() returns table(id uuid,kind text,target_id uuid,reason text,status text,created_at timestamptz,updated_at timestamptz) language sql stable security invoker set search_path='' as $$select * from marketplace_private.my_safety_reports()$$;
create function marketplace.admin_safety_reports() returns table(id uuid,kind text,target_id uuid,reported_user uuid,reporter_id uuid,reason text,details text,status text,created_at timestamptz,updated_at timestamptz,resolution text) language sql stable security invoker set search_path='' as $$select * from marketplace_private.admin_safety_reports()$$;
create function marketplace.review_safety_report(target uuid,revision timestamptz,outcome text,note text) returns void language sql security invoker set search_path='' as $$select marketplace_private.review_safety_report(target,revision,outcome,note)$$;
revoke all on function marketplace_private.safety_target(text,uuid),marketplace_private.guard_blocked_contact(),marketplace_private.submit_safety_report(text,uuid,text,text),marketplace_private.set_conversation_block(text,uuid,boolean),marketplace_private.conversation_block_status(text,uuid),marketplace_private.my_safety_reports(),marketplace_private.admin_safety_reports(),marketplace_private.review_safety_report(uuid,timestamptz,text,text),marketplace.submit_safety_report(text,uuid,text,text),marketplace.set_conversation_block(text,uuid,boolean),marketplace.conversation_block_status(text,uuid),marketplace.my_safety_reports(),marketplace.admin_safety_reports(),marketplace.review_safety_report(uuid,timestamptz,text,text) from public,anon,authenticated;
grant execute on function marketplace_private.submit_safety_report(text,uuid,text,text),marketplace_private.set_conversation_block(text,uuid,boolean),marketplace_private.conversation_block_status(text,uuid),marketplace_private.my_safety_reports(),marketplace_private.admin_safety_reports(),marketplace_private.review_safety_report(uuid,timestamptz,text,text),marketplace.submit_safety_report(text,uuid,text,text),marketplace.set_conversation_block(text,uuid,boolean),marketplace.conversation_block_status(text,uuid),marketplace.my_safety_reports(),marketplace.admin_safety_reports(),marketplace.review_safety_report(uuid,timestamptz,text,text) to authenticated;
commit;