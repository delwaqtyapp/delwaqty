-- 411 pgTAP: chat/complaints/profiles storage scope — no global admin bypass.
-- STAGING ONLY. Rolls everything back. Storage policies live on storage.objects.
BEGIN;
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT policyname, qual, with_check FROM pg_policies
            WHERE schemaname = 'storage' AND tablename = 'objects'
              AND policyname LIKE ANY (ARRAY['chat_attachments_%', 'complaints_%', 'profiles_%']) LOOP
    ASSERT position('is_admin()' in COALESCE(r.qual, '')) = 0
      AND position('is_admin()' in COALESCE(r.with_check, '')) = 0,
      format('411: %s must not carry a bare is_admin() bypass', r.policyname);
  END LOOP;
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage'
    AND tablename = 'objects' AND policyname = 'chat_attachments_select_participant'),
    '411: chat_attachments participant SELECT must exist';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage'
    AND tablename = 'objects' AND policyname = 'complaints_select_owner'),
    '411: complaints owner SELECT must exist';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage'
    AND tablename = 'objects' AND policyname = 'profiles_insert_owner'),
    '411: profiles owner INSERT must exist';
END $$;
SELECT 'PASS411: storage scope has no global admin bypass' result;
ROLLBACK;
