begin;
create or replace function marketplace_private.verified_user() returns boolean language sql stable security definer set search_path='' as $$
select marketplace_private.account_active(auth.uid()) and not exists(select 1 from (select version from marketplace_private.policy_versions where approved_at is not null order by approved_at desc,version desc limit 1) v where not exists(select 1 from marketplace_private.policy_acceptances a where a.user_id=auth.uid() and a.version=v.version))
$$;
commit;