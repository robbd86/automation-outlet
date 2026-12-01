begin;
do $$begin
 if not exists(select 1 from vault.secrets where name='ao_catalog_preview_token') then
 perform vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'ao_catalog_preview_token','Read-only protected catalogue preview capability');
 end if;
end$$;
create function marketplace_private.catalog_preview(token text,kind text,target uuid default null,slot integer default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if token is null or length(token)<>64 or not exists(select 1 from vault.decrypted_secrets s where s.name='ao_catalog_preview_token' and extensions.digest(s.decrypted_secret,'sha256')=extensions.digest(token,'sha256')) then raise exception 'Catalogue access denied' using errcode='42501';end if;
 if kind not in ('index','listing','wanted','photo') or kind is null then raise exception 'Invalid catalogue request';end if;
 if kind='photo' then
 if target is null or slot is null or slot not between 1 and 8 then return null;end if;
 select to_jsonb(o.name) into result from marketplace.listings l join storage.objects o on o.bucket_id='ao-listing-photos' and o.name=l.seller_id::text||'/'||l.id::text||'/'||slot::text||'.jpg'
 where l.id=target and l.status='published' and l.expires_at>now() and marketplace_private.seller_is_approved(l.seller_id);
 return result;
 elsif kind='wanted' then
 select jsonb_build_object('id',w.id,'manufacturer',w.manufacturer,'part_number',w.part_number,'quantity',w.quantity,'condition',w.condition,'urgency',w.urgency,'budget_pence',w.budget_pence,'required_by',w.required_by,'description',w.description,'updated_at',w.updated_at,'expires_at',w.expires_at) into result from marketplace.wanted_parts w where w.id=target and w.status='published' and w.expires_at>now();
 return result;
 elsif kind='listing' then
 select jsonb_build_object('id',l.id,'manufacturer',l.manufacturer,'part_number',l.part_number,'title',l.title,'category',l.category,'condition',l.condition,'description',l.description,'price_pence',l.price_pence,'quantity',l.quantity,'vat_treatment',l.vat_treatment,'delivery',l.delivery,'region',l.region,'updated_at',l.updated_at,'expires_at',l.expires_at,'photos',coalesce((select jsonb_agg(i order by i) from generate_series(1,8) i where exists(select 1 from storage.objects o where o.bucket_id='ao-listing-photos' and o.name=l.seller_id::text||'/'||l.id::text||'/'||i::text||'.jpg')),'[]'::jsonb)) into result from marketplace.listings l where l.id=target and l.status='published' and l.expires_at>now() and marketplace_private.seller_is_approved(l.seller_id);
 return result;
 else
 select jsonb_build_object('listings',coalesce((select jsonb_agg(to_jsonb(x)) from (select l.id,l.manufacturer,l.part_number,l.title,l.category,l.condition,l.price_pence,l.quantity,l.vat_treatment,l.region,l.updated_at,l.expires_at from marketplace.listings l where l.status='published' and l.expires_at>now() and marketplace_private.seller_is_approved(l.seller_id) order by l.created_at desc,l.id limit 500)x),'[]'::jsonb),'wanted',coalesce((select jsonb_agg(to_jsonb(x)) from (select w.id,w.manufacturer,w.part_number,w.quantity,w.condition,w.urgency,w.updated_at,w.expires_at from marketplace.wanted_parts w where w.status='published' and w.expires_at>now() order by w.created_at desc,w.id limit 500)x),'[]'::jsonb)) into result;
 return result;
 end if;
end $$;
create function marketplace.catalog_preview(token text,kind text,target uuid default null,slot integer default null) returns jsonb language sql stable security invoker set search_path='' as $$select marketplace_private.catalog_preview(token,kind,target,slot)$$;
revoke all on function marketplace_private.catalog_preview(text,text,uuid,integer),marketplace.catalog_preview(text,text,uuid,integer) from public,anon,authenticated;
grant execute on function marketplace_private.catalog_preview(text,text,uuid,integer),marketplace.catalog_preview(text,text,uuid,integer) to service_role;
commit;