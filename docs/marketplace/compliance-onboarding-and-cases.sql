begin;
create table marketplace_private.business_declarations(user_id uuid primary key references auth.users(id) on delete cascade,business_name text not null,representative text not null,region text not null,declared_at timestamptz not null default clock_timestamp(),reviewed_at timestamptz,reviewed_by uuid references auth.users(id) on delete set null,review_status text not null default 'pending' check(review_status in('pending','verified','rejected','superseded')),review_note text check(char_length(review_note)<=500));
create table marketplace_private.compliance_cases(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id) on delete cascade,kind text not null check(kind in('appeal','privacy_access','privacy_correction','privacy_erasure','privacy_other','service_complaint')),reference text not null check(char_length(reference)<=100),description text not null check(char_length(description) between 1 and 1000),status text not null default 'open' check(status in('open','reviewing','closed')),created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),response text check(char_length(response)<=1000),reviewer uuid references auth.users(id) on delete set null);
create index compliance_cases_user_date on marketplace_private.compliance_cases(user_id,created_at desc);
alter table marketplace_private.business_declarations enable row level security;
alter table marketplace_private.compliance_cases enable row level security;
revoke all on marketplace_private.business_declarations,marketplace_private.compliance_cases from public,anon,authenticated;
-- Access to rights and appeals remains possible after marketplace restriction or a new terms version.
create function marketplace_private.compliance_member() returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from auth.users u join marketplace_private.preview_members m on m.user_id=u.id join auth.sessions s on s.user_id=u.id where u.id=auth.uid() and u.email_confirmed_at is not null and not u.is_anonymous and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now()))
$$;
create function marketplace_private.declare_business(adult boolean,gb_trade boolean,authority boolean) returns void language plpgsql security definer set search_path='' as $$
declare p marketplace.profiles%rowtype;
begin
if not marketplace_private.verified_user() or not marketplace_private.compliance_member() then raise exception 'Admitted account required' using errcode='42501';end if;
if adult is distinct from true or gb_trade is distinct from true or authority is distinct from true then raise exception 'All declarations required';end if;
select * into p from marketplace.profiles where user_id=auth.uid() for update;
if not found then raise exception 'Save your business profile first';end if;
if exists(select 1 from marketplace_private.business_declarations where user_id=auth.uid() and review_status in('pending','verified') and business_name=p.company_name and representative=p.display_name and region=p.region) then return;end if;
insert into marketplace_private.business_declarations(user_id,business_name,representative,region) values(auth.uid(),p.company_name,p.display_name,p.region)
on conflict(user_id) do update set business_name=excluded.business_name,representative=excluded.representative,region=excluded.region,declared_at=clock_timestamp(),reviewed_at=null,reviewed_by=null,review_status='pending',review_note=null;
end $$;
create function marketplace_private.guard_seller_review() returns trigger language plpgsql security definer set search_path='' as $$
begin
if new.revoked_at is null and not exists(select 1 from marketplace_private.business_declarations d join marketplace.profiles p on p.user_id=d.user_id where d.user_id=new.user_id and d.review_status='verified' and d.business_name=p.company_name and d.representative=p.display_name and d.region=p.region and marketplace_private.account_active(d.user_id)) then raise exception 'Verified business review required before seller approval';end if;
return new;
end $$;
create trigger launch_require_business_review before insert or update of approved_at,revoked_at on marketplace.seller_approvals for each row execute function marketplace_private.guard_seller_review();
create function marketplace_private.invalidate_business_review() returns trigger language plpgsql security definer set search_path='' as $$
begin
if (new.company_name,new.display_name,new.region) is distinct from (old.company_name,old.display_name,old.region) then
update marketplace_private.business_declarations set review_status='superseded' where user_id=old.user_id and review_status<>'superseded';
update marketplace.seller_approvals set revoked_at=now() where user_id=old.user_id and revoked_at is null;
update marketplace.listings set status='withdrawn',expires_at=null where seller_id=old.user_id and status='published';
end if;return new;
end $$;
create trigger launch_invalidate_business_review after update of company_name,display_name,region on marketplace.profiles for each row execute function marketplace_private.invalidate_business_review();
create function marketplace_private.review_business(target uuid,revision timestamptz,decision text,note text) returns void language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Administrator required' using errcode='42501';end if;
if decision is null or decision not in('verified','rejected') or note is null or char_length(trim(note)) not between 1 and 500 then raise exception 'Review evidence note required';end if;
perform 1 from marketplace.profiles where user_id=target for update;
update marketplace_private.business_declarations d set review_status=decision,reviewed_at=clock_timestamp(),reviewed_by=auth.uid(),review_note=trim(note) where d.user_id=target and d.declared_at=revision and d.review_status='pending' and exists(select 1 from marketplace.profiles p where p.user_id=target and p.company_name=d.business_name and p.display_name=d.representative and p.region=d.region);
if not found then raise exception 'Review changed; refresh';end if;
insert into marketplace_private.security_events(actor_id,event_type,target_id,detail) values(auth.uid(),'business_review_'||decision,target,'Business eligibility review recorded');
end $$;
create function marketplace_private.submit_compliance_case(kind_id text,reference_id text,details text) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
if not marketplace_private.compliance_member() then raise exception 'Verified session required' using errcode='42501';end if;
if kind_id is null or kind_id not in('appeal','privacy_access','privacy_correction','privacy_erasure','privacy_other','service_complaint') or details is null or char_length(trim(details)) not between 1 and 1000 or char_length(coalesce(reference_id,''))>100 then raise exception 'Check request details';end if;
perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,182));
if (select count(*) from marketplace_private.compliance_cases where user_id=auth.uid() and created_at>now()-interval '24 hours')>=10 then raise exception 'Daily case limit reached; use the operator contact route for urgent or statutory requests';end if;
insert into marketplace_private.compliance_cases(user_id,kind,reference,description) values(auth.uid(),kind_id,trim(coalesce(reference_id,'')),trim(details)) returning id into result;return result;
end $$;
create function marketplace_private.my_compliance() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
if not marketplace_private.compliance_member() then raise exception 'Verified session required' using errcode='42501';end if;
return jsonb_build_object('can_declare',marketplace_private.verified_user(),'declaration',(select jsonb_build_object('status',review_status,'declared_at',declared_at,'reviewed_at',reviewed_at) from marketplace_private.business_declarations where user_id=auth.uid()),'cases',coalesce((select jsonb_agg(to_jsonb(c) order by c.created_at desc) from (select id,kind,reference,description,status,created_at,updated_at,response from marketplace_private.compliance_cases where user_id=auth.uid() order by created_at desc limit 100)c),'[]'::jsonb));
end $$;
create function marketplace_private.admin_compliance() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Administrator required' using errcode='42501';end if;
return jsonb_build_object('reviews',coalesce((select jsonb_agg(to_jsonb(d)) from (select user_id,business_name,representative,region,declared_at,review_status,review_note from marketplace_private.business_declarations order by (review_status='pending') desc,declared_at desc limit 200)d),'[]'::jsonb),'cases',coalesce((select jsonb_agg(to_jsonb(c)) from (select id,kind,reference,description,status,created_at,updated_at,response from marketplace_private.compliance_cases order by (status<>'closed') desc,created_at limit 200)c),'[]'::jsonb));
end $$;
create function marketplace_private.review_compliance_case(target uuid,revision timestamptz,next_status text,reply text) returns void language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Administrator required' using errcode='42501';end if;
if next_status is null or next_status not in('reviewing','closed') or reply is null or char_length(trim(reply)) not between 1 and 1000 then raise exception 'Outcome or progress response required';end if;
update marketplace_private.compliance_cases set status=next_status,response=trim(reply),reviewer=auth.uid(),updated_at=clock_timestamp() where id=target and updated_at=revision and status<>'closed';
if not found then raise exception 'Case changed; refresh';end if;
insert into marketplace_private.security_events(actor_id,event_type,target_id,detail) values(auth.uid(),'compliance_case_'||next_status,target,'Case response recorded');
end $$;
create function marketplace.declare_business(adult boolean,gb_trade boolean,authority boolean) returns void language sql security invoker set search_path='' as $$select marketplace_private.declare_business(adult,gb_trade,authority)$$;
revoke all on function marketplace.declare_business(boolean,boolean,boolean),marketplace_private.declare_business(boolean,boolean,boolean) from public,anon,authenticated;
grant execute on function marketplace.declare_business(boolean,boolean,boolean),marketplace_private.declare_business(boolean,boolean,boolean) to authenticated;
create function marketplace.review_business(target uuid,revision timestamptz,decision text,note text) returns void language sql security invoker set search_path='' as $$select marketplace_private.review_business(target,revision,decision,note)$$;
revoke all on function marketplace.review_business(uuid,timestamptz,text,text),marketplace_private.review_business(uuid,timestamptz,text,text) from public,anon,authenticated;
grant execute on function marketplace.review_business(uuid,timestamptz,text,text),marketplace_private.review_business(uuid,timestamptz,text,text) to authenticated;
create function marketplace.submit_compliance_case(kind_id text,reference_id text,details text) returns uuid language sql security invoker set search_path='' as $$select marketplace_private.submit_compliance_case(kind_id,reference_id,details)$$;
revoke all on function marketplace.submit_compliance_case(text,text,text),marketplace_private.submit_compliance_case(text,text,text) from public,anon,authenticated;
grant execute on function marketplace.submit_compliance_case(text,text,text),marketplace_private.submit_compliance_case(text,text,text) to authenticated;
create function marketplace.my_compliance() returns jsonb language sql security invoker set search_path='' as $$select marketplace_private.my_compliance()$$;
revoke all on function marketplace.my_compliance(),marketplace_private.my_compliance() from public,anon,authenticated;
grant execute on function marketplace.my_compliance(),marketplace_private.my_compliance() to authenticated;
create function marketplace.admin_compliance() returns jsonb language sql security invoker set search_path='' as $$select marketplace_private.admin_compliance()$$;
revoke all on function marketplace.admin_compliance(),marketplace_private.admin_compliance() from public,anon,authenticated;
grant execute on function marketplace.admin_compliance(),marketplace_private.admin_compliance() to authenticated;
create function marketplace.review_compliance_case(target uuid,revision timestamptz,next_status text,reply text) returns void language sql security invoker set search_path='' as $$select marketplace_private.review_compliance_case(target,revision,next_status,reply)$$;
revoke all on function marketplace.review_compliance_case(uuid,timestamptz,text,text),marketplace_private.review_compliance_case(uuid,timestamptz,text,text) from public,anon,authenticated;
grant execute on function marketplace.review_compliance_case(uuid,timestamptz,text,text),marketplace_private.review_compliance_case(uuid,timestamptz,text,text) to authenticated;
revoke all on function marketplace_private.compliance_member(),marketplace_private.guard_seller_review(),marketplace_private.invalidate_business_review() from public,anon,authenticated;
commit;