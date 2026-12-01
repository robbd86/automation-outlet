begin;
create table marketplace_private.seller_import_batches(seller_id uuid not null references auth.users(id) on delete cascade,batch_id uuid not null,row_count integer not null check(row_count between 1 and 100),payload_hash bytea not null,created_at timestamptz not null default now(),primary key(seller_id,batch_id));
create table marketplace_private.listing_view_days(listing_id uuid not null references marketplace.listings(id) on delete cascade,viewer_id uuid not null references auth.users(id) on delete cascade,view_day date not null,primary key(listing_id,viewer_id,view_day));
alter table marketplace_private.seller_import_batches enable row level security;
alter table marketplace_private.listing_view_days enable row level security;
revoke all on marketplace_private.seller_import_batches,marketplace_private.listing_view_days from public,anon,authenticated;
create function marketplace_private.seller_listing_action(target uuid,action text,revision timestamptz) returns void language plpgsql security definer set search_path='' as $$
declare l marketplace.listings%rowtype;uid uuid:=auth.uid();
begin
 if uid is null or not marketplace_private.verified_user() then raise exception 'Verified account required' using errcode='42501';end if;
 select * into l from marketplace.listings where id=target and seller_id=uid for update;
 if not found then raise exception 'Listing unavailable' using errcode='42501';end if;
 if revision is distinct from l.updated_at then raise exception 'Listing changed; refresh';end if;
 if action='withdraw' and l.status='published' then update marketplace.listings set status='withdrawn',expires_at=null where id=target;
 elsif action='edit' and l.status='published' then update marketplace.listings set status='draft',expires_at=null where id=target;
 elsif action='sold' and l.status in ('published','withdrawn') then update marketplace.listings set status='sold',expires_at=null where id=target;
 elsif action='renew' and l.status='published' and l.expires_at<=now()+interval '7 days' and marketplace_private.seller_is_approved(uid) then update marketplace.listings set status='pending',expires_at=null where id=target;
 else raise exception 'Action unavailable for this listing';end if;
end $$;
create function marketplace_private.seller_import(batch uuid,items jsonb) returns integer language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();n integer;prior marketplace_private.seller_import_batches%rowtype;rec jsonb;hash bytea;
begin
 if uid is null or not marketplace_private.verified_user() or not exists(select 1 from marketplace.profiles where user_id=uid) then raise exception 'Verified account and profile required' using errcode='42501';end if;
 if batch is null or items is null or jsonb_typeof(items)<>'array' or octet_length(items::text)>400000 then raise exception 'Invalid import';end if;
 n:=jsonb_array_length(items);if n not between 1 and 100 then raise exception 'Import 1-100 rows at a time';end if;
 hash:=extensions.digest(items::text,'sha256');
 perform pg_advisory_xact_lock(hashtextextended(uid::text,81));
 select * into prior from marketplace_private.seller_import_batches where seller_id=uid and batch_id=batch;
 if found then if prior.payload_hash is distinct from hash then raise exception 'Batch ID already used for another file';end if;return prior.row_count;end if;
 if coalesce((select sum(row_count) from marketplace_private.seller_import_batches where seller_id=uid and created_at>now()-interval '24 hours'),0)+n>200 then raise exception 'Daily import limit: 200 rows';end if;
 for rec in select value from jsonb_array_elements(items) loop
 if jsonb_typeof(rec)<>'object' then raise exception 'Invalid import row';end if;
 insert into marketplace.listings(seller_id,manufacturer,part_number,title,category,condition,description,price_pence,quantity,vat_treatment,delivery,region,status)
 values(uid,trim(rec->>'manufacturer'),trim(rec->>'part_number'),trim(rec->>'title'),rec->>'category',rec->>'condition',trim(rec->>'description'),(rec->>'price_pence')::integer,(rec->>'quantity')::integer,rec->>'vat_treatment',rec->>'delivery',trim(rec->>'region'),'draft');
 end loop;
 insert into marketplace_private.seller_import_batches(seller_id,batch_id,row_count,payload_hash) values(uid,batch,n,hash);
 return n;
end $$;
create function marketplace_private.record_listing_view(target uuid) returns void language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();
begin
 if uid is null or not marketplace_private.verified_user() then return;end if;
 if exists(select 1 from marketplace.listings l where l.id=target and l.seller_id<>uid and l.status='published' and l.expires_at>now() and marketplace_private.seller_is_approved(l.seller_id)) then
 insert into marketplace_private.listing_view_days(listing_id,viewer_id,view_day) values(target,uid,(now() at time zone 'UTC')::date) on conflict do nothing;
 end if;
end $$;
create function marketplace_private.seller_listing_metrics() returns table(listing_id uuid,views_30d bigint,enquiries bigint) language sql stable security definer set search_path='' as $$
select l.id,(select count(*) from marketplace_private.listing_view_days v where v.listing_id=l.id and v.view_day>=(now() at time zone 'UTC')::date-29),(select count(*) from marketplace.enquiries e where e.listing_id=l.id)
from marketplace.listings l where l.seller_id=auth.uid() and marketplace_private.verified_user()
$$;
create function marketplace_private.seller_wanted_matches() returns table(listing_id uuid,wanted_id uuid,part_number text,manufacturer text,listing_title text,available_qty integer,requested_qty integer,condition text,requested_condition text,urgency text,budget_pence integer,price_pence integer,required_by date) language sql stable security definer set search_path='' as $$
select l.id,w.id,w.part_number,w.manufacturer,l.title,l.quantity,w.quantity,l.condition,w.condition,w.urgency,w.budget_pence,l.price_pence,w.required_by
from marketplace.listings l join marketplace.wanted_parts w on l.part_key=regexp_replace(upper(w.part_number),'[^A-Z0-9]','','g') and regexp_replace(upper(l.manufacturer),'[^A-Z0-9]','','g')=regexp_replace(upper(w.manufacturer),'[^A-Z0-9]','','g')
where l.seller_id=auth.uid() and marketplace_private.verified_user() and marketplace_private.seller_is_approved(auth.uid()) and l.status='published' and l.expires_at>now() and w.status='published' and w.expires_at>now() and w.buyer_id<>auth.uid() order by case w.urgency when 'Within 48 hours' then 0 when 'Within 7 days' then 1 else 2 end,w.created_at desc limit 200
$$;
create function marketplace.seller_listing_action(target uuid,action text,revision timestamptz) returns void language sql security invoker set search_path='' as $$select marketplace_private.seller_listing_action(target,action,revision)$$;
create function marketplace.seller_import(batch uuid,items jsonb) returns integer language sql security invoker set search_path='' as $$select marketplace_private.seller_import(batch,items)$$;
create function marketplace.record_listing_view(target uuid) returns void language sql security invoker set search_path='' as $$select marketplace_private.record_listing_view(target)$$;
create function marketplace.seller_listing_metrics() returns table(listing_id uuid,views_30d bigint,enquiries bigint) language sql stable security invoker set search_path='' as $$select * from marketplace_private.seller_listing_metrics()$$;
create function marketplace.seller_wanted_matches() returns table(listing_id uuid,wanted_id uuid,part_number text,manufacturer text,listing_title text,available_qty integer,requested_qty integer,condition text,requested_condition text,urgency text,budget_pence integer,price_pence integer,required_by date) language sql stable security invoker set search_path='' as $$select * from marketplace_private.seller_wanted_matches()$$;
revoke all on function marketplace_private.seller_listing_action(uuid,text,timestamptz),marketplace_private.seller_import(uuid,jsonb),marketplace_private.record_listing_view(uuid),marketplace_private.seller_listing_metrics(),marketplace_private.seller_wanted_matches(),marketplace.seller_listing_action(uuid,text,timestamptz),marketplace.seller_import(uuid,jsonb),marketplace.record_listing_view(uuid),marketplace.seller_listing_metrics(),marketplace.seller_wanted_matches() from public,anon,authenticated;
grant execute on function marketplace_private.seller_listing_action(uuid,text,timestamptz),marketplace_private.seller_import(uuid,jsonb),marketplace_private.record_listing_view(uuid),marketplace_private.seller_listing_metrics(),marketplace_private.seller_wanted_matches(),marketplace.seller_listing_action(uuid,text,timestamptz),marketplace.seller_import(uuid,jsonb),marketplace.record_listing_view(uuid),marketplace.seller_listing_metrics(),marketplace.seller_wanted_matches() to authenticated;
commit;