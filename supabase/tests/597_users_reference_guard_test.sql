-- 597: users_guard_account_fields blocks foreign/external document and photo references and
-- direct active_provider_category writes. Transaction-wrapped; every fixture rolls back.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  v_ok boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u1,u1::text||'@example.invalid'),(u2,u2::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (u1,u1::text||'@example.invalid'),(u2,u2::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  -- a legacy external value that must keep working while it is not being changed
  UPDATE public.users SET avatar_url = 'https://legacy.example.invalid/a.png' WHERE id = u1;

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);

  -- own paths and own public-storage URLs pass
  UPDATE public.users SET id_card_url = u1::text || '/documents/1_idcard.jpg' WHERE id = u1;
  UPDATE public.users SET trade_license_url = u1::text || '/documents/tl.pdf' WHERE id = u1;
  UPDATE public.users SET driving_license_url = u1::text || '/documents/dl.pdf' WHERE id = u1;
  UPDATE public.users SET profile_photo_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/' || u1::text || '/profile_photos/a.jpg' WHERE id = u1;
  UPDATE public.users SET avatar_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profiles/avatars/' || u1::text || '/a.jpg' WHERE id = u1;
  -- clearing to NULL passes; an untouched legacy value does not block other edits
  UPDATE public.users SET full_name = 'Z597 Name' WHERE id = u1;
  UPDATE public.users SET avatar_url = NULL WHERE id = u1;

  -- another user's folder: refused
  v_ok := false;
  BEGIN UPDATE public.users SET id_card_url = u2::text || '/documents/1_idcard.jpg' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: foreign id_card_url accepted';

  -- an external URL: refused
  v_ok := false;
  BEGIN UPDATE public.users SET avatar_url = 'https://evil.example.invalid/pixel.png' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: external avatar_url accepted';

  -- a storage URL whose folder is another user's uid: refused
  v_ok := false;
  BEGIN UPDATE public.users SET profile_photo_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/' || u2::text || '/a.jpg' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: foreign profile_photo_url accepted';

  -- an avatars-pathed URL under another user's uid: refused
  v_ok := false;
  BEGIN UPDATE public.users SET avatar_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profiles/avatars/' || u2::text || '/a.jpg' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: foreign avatars URL accepted';

  -- an external HOST carrying the caller's own uid folder: refused (host is pinned)
  v_ok := false;
  BEGIN UPDATE public.users SET profile_photo_url = 'https://evil.example.invalid/storage/v1/object/public/profile-photos/' || u1::text || '/pixel.png' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: external-host URL with own uid accepted';

  -- a signed URL (?token=...): refused (clients sign on demand, never store signed URLs)
  v_ok := false;
  BEGIN UPDATE public.users SET id_card_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/sign/identity-documents/' || u1::text || '/documents/x.pdf?token=abc' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: signed URL with token accepted';

  -- traversal / separator tricks in the path form: refused
  v_ok := false;
  BEGIN UPDATE public.users SET id_card_url = u1::text || '/../' || u2::text || '/documents/x.pdf' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: dot-dot path accepted';

  v_ok := false;
  BEGIN UPDATE public.users SET id_card_url = u1::text || '//documents/x.pdf' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: double-slash path accepted';

  v_ok := false;
  BEGIN UPDATE public.users SET id_card_url = u1::text || '/documents\x.pdf' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: backslash path accepted';

  -- traversal in the URL form: refused
  v_ok := false;
  BEGIN UPDATE public.users SET profile_photo_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/' || u1::text || '/../' || u2::text || '/a.jpg' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%your own upload%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: dot-dot URL accepted';

  -- direct active_provider_category write: refused
  v_ok := false;
  BEGIN UPDATE public.users SET active_provider_category = 'plumbing' WHERE id = u1;
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE '%switch_active_provider_profile%' THEN v_ok := true; END IF; END;
  ASSERT v_ok, '597: active_provider_category direct write accepted';

  PERFORM set_config('role','none',true);
END $$;
-- definer path (current_user not authenticated/anon): the RPCs keep working
UPDATE public.users SET active_provider_category = 'plumbing' WHERE id IN (SELECT id FROM public.users WHERE email LIKE '%@example.invalid' AND full_name = 'Z597 Name');
ROLLBACK;
