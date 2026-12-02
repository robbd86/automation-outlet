create or replace function marketplace_private.review_business(target uuid,revision timestamptz,decision text,note text) returns void language plpgsql security definer set search_path='' as $$
begin
if not marketplace_private.is_admin() then raise exception 'Administrator required' using errcode='42501';end if;
if decision is null or decision not in('verified','rejected') or note is null or char_length(trim(note)) not between 1 and 500 then raise exception 'Review evidence note required';end if;
perform 1 from marketplace.profiles where user_id=target for update;
update marketplace_private.business_declarations d set review_status=decision,reviewed_at=clock_timestamp(),reviewed_by=auth.uid(),review_note=trim(note) where d.user_id=target and d.declared_at=revision and d.review_status='pending' and exists(select 1 from marketplace.profiles p where p.user_id=target and p.company_name=d.business_name and p.display_name=d.representative and p.region=d.region);
if not found then raise exception 'Review changed; refresh';end if;
if decision='rejected' then update marketplace.seller_approvals set revoked_at=now() where user_id=target and revoked_at is null;update marketplace.listings set status='withdrawn',expires_at=null where seller_id=target and status='published';end if;
insert into marketplace_private.security_events(actor_id,event_type,target_id,detail) values(auth.uid(),'business_review_'||decision,target,'Business eligibility review recorded');
end $$;