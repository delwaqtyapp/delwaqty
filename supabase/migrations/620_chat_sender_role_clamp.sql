-- 620: a chat message cannot claim an admin sender.
-- Security finding on #418: the room UI decides the crown + "System owner" tag
-- from client-written fields (sender_type, is_from_admin, meta_data.sender_role),
-- so any participant could post a message that reads as the system owner.
-- The client now resolves the sender's real users row first (server-authoritative),
-- and this trigger is the server half: on INSERT the sender's real role decides.
--   * a real admin (users.role in the admin family) keeps whatever it sends,
--     including a deliberate downgrade (sender_type 'customer') - downgrades stay allowed;
--   * anyone else has is_from_admin forced false, an admin sender_type replaced by
--     their real user_type, and meta_data.sender_role replaced the same way.
-- auth.uid() reads the caller's JWT, so a definer RPC called by a user is still
-- clamped: only service-role / null-uid paths (cron, migrations, server jobs)
-- bypass the guard, and those are the paths that author system notices.
-- The same clamp covers the lateral spoofs: a customer cannot store
-- sender_type/meta 'driver' or 'provider' either; a privileged claim is always
-- rewritten to the sender's real user_type (delivery is normalized to driver).
-- The trigger runs BEFORE INSERT OR UPDATE: the own-row update policy would
-- otherwise let a sender rewrite its claims after insert. Real admins and
-- service/null-uid paths are unaffected.
-- The room-active guard (trg_chat_ensure_room_active) and the notify trigger are
-- unchanged; this one only rewrites the sender claims on the row being inserted.
-- Re-runnable. No top-level BEGIN/COMMIT.

-- Existing rows: report (never rewrite) messages whose sender is not an admin
-- but whose stored claims say admin. The trigger only governs new inserts; the
-- count is surfaced so the DB keeper can decide whether a cleanup is wanted.
DO $scan620$
DECLARE
  v_bad bigint;
  v_staff bigint;
BEGIN
  SELECT count(*) INTO v_bad
    FROM public.chat_messages m
    JOIN public.users u ON u.id = m.sender_id
   WHERE (
     u.role IS NULL
     OR u.role NOT IN ('owner','admin','super_admin','country_admin',
                       'governorate_admin','center_admin','village_admin')
   )
   AND (
     m.is_from_admin
     OR lower(btrim(coalesce(m.sender_type,''))) IN
        ('owner','admin','super_admin','country_admin','governorate_admin','center_admin','village_admin')
     OR lower(btrim(coalesce(m.meta_data ->> 'sender_role',''))) IN
        ('owner','admin','super_admin','country_admin','governorate_admin','center_admin','village_admin')
   );
  RAISE NOTICE '620: % existing chat messages carry an admin claim from a non-admin sender (left untouched)', v_bad;

  -- Admin-panel staff whose users.role is outside the admin family would read as
  -- customers under the clamp; report them (no rewrite).
  SELECT count(*) INTO v_staff
    FROM public.users u
   WHERE u.role_key IS NOT NULL
     AND (u.role IS NULL
          OR u.role NOT IN ('owner','admin','super_admin','country_admin',
                            'governorate_admin','center_admin','village_admin'));
  RAISE NOTICE '620: % admin-panel staff rows have a users.role outside the admin family (left untouched)', v_staff;
END
$scan620$;

CREATE OR REPLACE FUNCTION public.chat_messages_guard_sender_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- 620: the admin family, as users.role stores it.
  c_admin_roles constant text[] := ARRAY[
    'owner', 'admin', 'super_admin', 'country_admin',
    'governorate_admin', 'center_admin', 'village_admin'
  ];
  -- Every claim that outranks a plain customer.
  c_privileged_claims constant text[] := ARRAY[
    'owner', 'admin', 'super_admin', 'country_admin',
    'governorate_admin', 'center_admin', 'village_admin',
    'driver', 'provider', 'merchant'
  ];
  v_role text;
  v_type text;
  v_claim text;
  v_meta jsonb;
  v_real text;
BEGIN
  -- Server/definer paths are not client claims.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT u.role, u.user_type INTO v_role, v_type
    FROM public.users u WHERE u.id = NEW.sender_id;

  -- A real admin may send anything, including a downgrade.
  IF v_role = ANY (c_admin_roles) THEN
    RETURN NEW;
  END IF;

  v_real := COALESCE(NULLIF(btrim(v_type), ''), 'customer');
  IF v_real = 'delivery' THEN
    v_real := 'driver';
  END IF;
  IF v_real = ANY (c_admin_roles) THEN
    v_real := 'customer';
  END IF;

  NEW.is_from_admin := false;

  -- Any privileged claim must match the real type: admin family, driver,
  -- provider. A downgrade (real driver sending 'customer') is left alone.
  v_claim := lower(btrim(COALESCE(NEW.sender_type, '')));
  IF v_claim = 'delivery' THEN
    v_claim := 'driver';
  END IF;
  IF v_claim = ANY (c_privileged_claims) THEN
    NEW.sender_type := v_real;
  END IF;

  v_meta := COALESCE(NEW.meta_data, '{}'::jsonb);
  v_claim := lower(btrim(COALESCE(v_meta ->> 'sender_role', '')));
  IF v_claim = 'delivery' THEN
    v_claim := 'driver';
  END IF;
  IF v_claim = ANY (c_privileged_claims) THEN
    NEW.meta_data := jsonb_set(v_meta, '{sender_role}', to_jsonb(v_real));
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.chat_messages_guard_sender_role() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_chat_messages_guard_sender_role ON public.chat_messages;
CREATE TRIGGER trg_chat_messages_guard_sender_role
  BEFORE INSERT OR UPDATE ON public.chat_messages
  FOR EACH ROW EXECUTE FUNCTION public.chat_messages_guard_sender_role();

DO $post620$
BEGIN
  ASSERT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'trg_chat_messages_guard_sender_role'
       AND tgrelid = 'public.chat_messages'::regclass
       AND NOT tgisinternal
  ), '620: sender-role guard trigger was not created';
  ASSERT position('620:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_messages_guard_sender_role()'::regprocedure
  )) > 0, '620: guard function is not the 620 body';
END
$post620$;
