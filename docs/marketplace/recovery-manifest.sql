-- Run only against the explicitly selected marketplace source or isolated restore.
-- Aggregate counts, not a backup, and not proof that object bytes match.
select jsonb_build_object(
 'captured_at',clock_timestamp(),
 'users',(select count(*) from auth.users),
 'profiles',(select count(*) from marketplace.profiles),
 'listings',(select count(*) from marketplace.listings),
 'wanted_requests',(select count(*) from marketplace.wanted_parts),
 'enquiries',(select count(*) from marketplace.enquiries),
 'enquiry_replies',(select count(*) from marketplace.enquiry_replies),
 'wanted_threads',(select count(*) from marketplace.wanted_threads),
 'wanted_messages',(select count(*) from marketplace.wanted_messages),
 'photo_objects',(select count(*) from storage.objects where bucket_id='ao-listing-photos'),
 'photo_bytes',(select coalesce(sum(case when metadata->>'size' ~ '^[0-9]+$' then (metadata->>'size')::bigint else 0 end),0) from storage.objects where bucket_id='ao-listing-photos'),
 'policy_versions',(select count(*) from marketplace_private.policy_versions),
 'policy_acceptances',(select count(*) from marketplace_private.policy_acceptances),
 'email_preferences',(select count(*) from marketplace_private.email_preferences),
 'email_suppressions',(select count(*) from marketplace_private.email_suppressions),
 'email_claims',(select count(*) from marketplace_private.notification_test_delivery),
 'email_observations',(select count(*) from marketplace_private.email_delivery_observations),
 'reports',(select count(*) from marketplace_private.safety_reports),
 'migrations',(select count(*) from supabase_migrations.schema_migrations)
) as recovery_manifest;