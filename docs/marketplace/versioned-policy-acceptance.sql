begin;
create table marketplace_private.policy_versions(version text primary key check(char_length(version) between 1 and 80),document_sha256 text not null check(document_sha256 ~ '^[0-9a-f]{64}$'),document_body text not null check(char_length(document_body) between 1 and 100000),approved_at timestamptz,approved_by text,created_at timestamptz not null default now(),check((approved_at is null)=(approved_by is null)),check(document_sha256=encode(extensions.digest(document_body,'sha256'),'hex')));
create table marketplace_private.policy_acceptances(user_id uuid not null references auth.users(id) on delete cascade,version text not null references marketplace_private.policy_versions(version),accepted_at timestamptz not null default clock_timestamp(),primary key(user_id,version));
alter table marketplace_private.policy_versions enable row level security;
alter table marketplace_private.policy_acceptances enable row level security;
revoke all on marketplace_private.policy_versions,marketplace_private.policy_acceptances from public,anon,authenticated;
create function marketplace_private.policy_immutable() returns trigger language plpgsql set search_path='' as $$
begin if old.approved_at is not null then raise exception 'Approved policy versions are immutable; create a new version';end if;return case when tg_op='DELETE' then old else new end;end $$;
create trigger approved_policy_immutable before update or delete on marketplace_private.policy_versions for each row execute function marketplace_private.policy_immutable();
create function marketplace_private.current_policy() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v marketplace_private.policy_versions%rowtype;
begin
 if not marketplace_private.account_active(auth.uid()) then raise exception 'Admitted account required' using errcode='42501';end if;
 select * into v from marketplace_private.policy_versions where approved_at is not null order by approved_at desc,version desc limit 1;
 if not found then return null;end if;
 return jsonb_build_object('version',v.version,'document_sha256',v.document_sha256,'document_body',v.document_body,'accepted',exists(select 1 from marketplace_private.policy_acceptances a where a.user_id=auth.uid() and a.version=v.version));
end $$;
create function marketplace_private.accept_policy(version_id text,document_hash text) returns timestamptz language plpgsql security definer set search_path='' as $$
declare v marketplace_private.policy_versions%rowtype; t timestamptz;
begin
 if not marketplace_private.account_active(auth.uid()) then raise exception 'Admitted account required' using errcode='42501';end if;
 select * into v from marketplace_private.policy_versions where approved_at is not null order by approved_at desc,version desc limit 1;
 if not found or v.version is distinct from version_id or v.document_sha256 is distinct from document_hash then raise exception 'No matching approved policy; refresh';end if;
 insert into marketplace_private.policy_acceptances(user_id,version) values(auth.uid(),v.version) on conflict do nothing;
 select accepted_at into t from marketplace_private.policy_acceptances where user_id=auth.uid() and version=v.version;
 return t;
end $$;
create function marketplace.current_policy() returns jsonb language sql stable security invoker set search_path='' as $$select marketplace_private.current_policy()$$;
create function marketplace.accept_policy(version_id text,document_hash text) returns timestamptz language sql security invoker set search_path='' as $$select marketplace_private.accept_policy(version_id,document_hash)$$;
revoke all on function marketplace_private.policy_immutable(),marketplace_private.current_policy(),marketplace_private.accept_policy(text,text),marketplace.current_policy(),marketplace.accept_policy(text,text) from public,anon,authenticated;
grant execute on function marketplace_private.current_policy(),marketplace_private.accept_policy(text,text),marketplace.current_policy(),marketplace.accept_policy(text,text) to authenticated;
commit;