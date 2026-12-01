begin;
create function marketplace_private.admin_session_live(require_mfa boolean) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from auth.sessions s
where s.id::text=auth.jwt()->>'session_id' and s.user_id=auth.uid()
and (s.not_after is null or s.not_after>now())
and (not require_mfa or (s.aal::text='aal2' and auth.jwt()->>'aal'='aal2' and exists(select 1 from auth.mfa_factors f where f.user_id=s.user_id and f.status='verified'))))
$$;
revoke all on function marketplace_private.admin_session_live(boolean) from public,anon,authenticated;
create or replace function marketplace_private.is_admin() returns boolean language sql stable security definer set search_path='' as $$
select marketplace_private.verified_user() and exists(select 1 from marketplace_private.admin_members where user_id=auth.uid()) and exists(select 1 from marketplace_private.launch_security_settings s where s.singleton and marketplace_private.admin_session_live(s.admin_mfa_required))
$$;
create or replace function marketplace_private.security_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not marketplace_private.verified_user() or not exists(select 1 from marketplace_private.admin_members where user_id=auth.uid()) or not marketplace_private.admin_session_live(false) then raise exception 'Administrator session required' using errcode='42501';end if;
 return (select jsonb_build_object('mfa_required',admin_mfa_required,'mfa_enrolled',exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'),'aal2',marketplace_private.admin_session_live(true),'messaging_paused',messaging_paused,'notifications_paused',notifications_paused) from marketplace_private.launch_security_settings where singleton);
end $$;
create or replace function marketplace_private.require_admin_mfa() returns void language plpgsql security definer set search_path='' as $$
begin
 if not marketplace_private.verified_user() or not exists(select 1 from marketplace_private.admin_members where user_id=auth.uid()) or not marketplace_private.admin_session_live(true) then raise exception 'Verified administrator MFA session required' using errcode='42501';end if;
 update marketplace_private.launch_security_settings set admin_mfa_required=true where singleton and not admin_mfa_required;
 if found then insert into marketplace_private.security_events(actor_id,event_type,detail) values(auth.uid(),'admin_mfa_required','Administrator MFA enforcement enabled');end if;
end $$;
commit;