-- 484: notification texts reach Arabic users in Arabic. Many server functions
-- write English titles/bodies; the push shows the server text as is. One
-- BEFORE INSERT trigger rewrites the known English texts to Egyptian Arabic
-- when the recipient's language is not 'en' (null counts as Arabic, the app
-- default). English recipients and unknown texts are left untouched.
CREATE OR REPLACE FUNCTION public._notifications_localize_ar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_lang text;
  v_t text := NEW.title;
  v_b text := NEW.body;
  m text[];
BEGIN
  IF v_t IS NULL OR v_t !~ '^[A-Za-z]' THEN
    RETURN NEW;
  END IF;
  SELECT language INTO v_lang FROM public.users WHERE id = NEW.user_id;
  IF coalesce(v_lang, 'ar') = 'en' THEN
    RETURN NEW;
  END IF;

  CASE v_t
    WHEN 'Moderation' THEN
      NEW.title := 'إجراء على الحساب';
      NEW.body := CASE v_b
        WHEN 'Your account has been suspended.' THEN 'تم إيقاف حسابك.'
        WHEN 'Your account status has been restored.' THEN 'تمت إعادة تفعيل حسابك.'
        WHEN 'Your account has been restricted.' THEN 'تم تقييد حسابك.'
        ELSE v_b END;
    WHEN 'New customer message' THEN
      NEW.title := 'رسالة عميل جديدة';
      NEW.body := CASE v_b WHEN 'A customer replied in support chat' THEN 'عميل رد في محادثة الدعم' ELSE v_b END;
    WHEN 'New support message' THEN
      NEW.title := 'رسالة جديدة من الدعم';
      NEW.body := CASE v_b WHEN 'You have a new reply in support chat' THEN 'عندك رد جديد في محادثة الدعم' ELSE v_b END;
    WHEN 'New support chat assigned' THEN
      NEW.title := 'محادثة دعم جديدة';
      NEW.body := 'تم تعيين محادثة دعم جديدة ليك.';
    WHEN 'Service Line Approved' THEN
      NEW.title := 'تمت الموافقة على خط الخدمة';
      m := regexp_match(v_b, '^Your additional service line \((.*)\) is now active!$');
      IF m IS NOT NULL THEN NEW.body := 'خط الخدمة الإضافي (' || m[1] || ') بقى شغال!'; END IF;
    WHEN 'New top-up request' THEN
      NEW.title := 'طلب شحن رصيد جديد';
      m := regexp_match(v_b, '^A top-up request for (.*) EGP is pending your approval\.$');
      IF m IS NOT NULL THEN NEW.body := 'طلب شحن بمبلغ ' || m[1] || ' جنيه في انتظار موافقتك.'; END IF;
    WHEN 'New complaint' THEN
      NEW.title := 'شكوى جديدة';
      NEW.body := CASE v_b WHEN 'A new complaint requires review' THEN 'فيه شكوى جديدة محتاجة مراجعة' ELSE v_b END;
    WHEN 'Chat Closed' THEN
      NEW.title := 'تم إغلاق المحادثة';
      NEW.body := CASE v_b WHEN 'Your support chat has been closed. If you need further help, open a new chat.'
        THEN 'تم إغلاق محادثة الدعم. لو محتاج مساعدة افتح محادثة جديدة.' ELSE v_b END;
    WHEN 'Admin Note Added' THEN
      NEW.title := 'تمت إضافة ملاحظة';
      NEW.body := CASE v_b WHEN 'An administrator has added a note to your complaint.'
        THEN 'أضاف المسؤول ملاحظة على شكواك.' ELSE v_b END;
    WHEN 'Top-up rejected' THEN
      NEW.title := 'تم رفض طلب الشحن';
      NEW.body := CASE v_b WHEN 'Your top-up request was not approved.' THEN 'لم تتم الموافقة على طلب شحن رصيدك.' ELSE v_b END;
    WHEN 'Top-up approved', 'Account funded' THEN
      NEW.title := CASE v_t WHEN 'Top-up approved' THEN 'تمت الموافقة على الشحن' ELSE 'تم شحن حسابك' END;
      m := regexp_match(v_b, '^Your wallet was credited with (.*)$');
      IF m IS NOT NULL THEN NEW.body := 'تم إضافة ' || m[1] || ' إلى محفظتك'; END IF;
    WHEN 'Complaint assigned to you' THEN
      NEW.title := 'تم تعيين شكوى ليك';
      NEW.body := CASE v_b WHEN 'A complaint has been assigned to you for review.' THEN 'تم تعيين شكوى ليك للمراجعة.' ELSE v_b END;
    WHEN 'Support chat escalated' THEN
      NEW.title := 'تم تصعيد محادثة الدعم';
      NEW.body := CASE v_b WHEN 'Your chat has been escalated to the next support level.' THEN 'تم تصعيد محادثتك للمستوى التالي من الدعم.' ELSE v_b END;
    WHEN 'Escalated complaint assigned' THEN
      NEW.title := 'شكوى مصعّدة';
      NEW.body := CASE v_b WHEN 'An escalated complaint requires your review.' THEN 'فيه شكوى مصعّدة محتاجة مراجعتك.' ELSE v_b END;
    WHEN 'Complaint update' THEN
      NEW.title := 'تحديث على الشكوى';
      m := regexp_match(v_b, '^Your complaint status changed to (.*)$');
      IF m IS NOT NULL THEN NEW.body := 'تغيّرت حالة شكواك إلى ' || m[1]; END IF;
    WHEN 'Verification re-submitted' THEN
      NEW.title := 'تم إعادة إرسال التوثيق';
      NEW.body := CASE v_b WHEN 'Your documents are under review again.' THEN 'مستنداتك تحت المراجعة مرة تانية.' ELSE v_b END;
    WHEN 'Admin account created' THEN
      NEW.title := 'تم إنشاء حساب مسؤول';
      m := regexp_match(v_b, '^You now have admin access\. Your supervisor is (.*)$');
      IF m IS NOT NULL THEN NEW.body := 'بقى عندك صلاحية مسؤول. المشرف عليك: ' || m[1]; END IF;
    ELSE
      NULL;
  END CASE;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public._notifications_localize_ar() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS notifications_localize_ar ON public.notifications;
CREATE TRIGGER notifications_localize_ar
  BEFORE INSERT ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION public._notifications_localize_ar();
