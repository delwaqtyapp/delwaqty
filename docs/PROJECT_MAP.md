# PROJECT_MAP — خريطة ما اتأكد منه

اقرا الخريطة الأول كل session. لو جاوبت سؤالك، متفتحش المصدر تتأكد.
لو مش جاوبت، اقرا المصدر مرة واحدة، وبعدين ضيف إدخال قبل أي حاجة تانية.
كل إدخال أربع سطور وبس. قبل ما تتصرف على إدخال، شغّل فحصه.
لو الفحص فشل، علّم الإدخال STALE بالتاريخ وأعد التحقق مرة واحدة.
متمسحش إدخال — علّمه superseded وقول إيه اللي حل مكانه.
الخريطة متكومّتة في الريبو. لو حاجة أعادت كتابتها، ده عيب تبلّغ عنه.
سطر الفحص بيتشغّل وقت الاستخدام، مش وقت الكتابة. إدخال اتفحص وقت الكتابة بس = قيمة متذكّرة لابسة شكل قياس.
اختبار مشفتهوش بيفشل مش اختبار: قبل ما تثق في أخضر، خليه أحمر مرة واحدة.
في كل تقرير، سمّي اللي مش قادر تتأكد منه. الفجوة المعلنة أغلى من عشرة صح مش كسبتهم.
الإدخال ميقولش قيمة بتتحرك — يقول الحقيقة وإزاي تتحقق منها. القيمة اللي بتتحرك مكانها سطر الفحص مش سطر الحقيقة.

[001] Fact: Master's head is the commit named by origin/master.
      Where: git log origin/master
      Verified: 2026-12-07 on origin/master
      Check: git log --oneline -1 origin/master

[002] Fact: The quarantine table and its ceiling live in .github/workflows/ci.yml; the table's entry count and the ceiling value are read from there.
      Where: .github/workflows/ci.yml
      Verified: 2026-12-07 on origin/master
      Check: grep -c 'supabase/tests/.*|.*|.*|' .github/workflows/ci.yml; grep QUARANTINE_CEILING .github/workflows/ci.yml

[003] Fact: The local pgTAP pipeline needs PG 17 and applies the full migration chain on delwaqty_q1 (port 5434); file 400's failure is reproducible.
      Where: QUARANTINE_PIPELINE.md in worktree delwaqty-quarantine-24 (recipe; not yet in repo)
      Verified: 2026-12-07 on origin/master
      Check: registry count on delwaqty_q1 equals the migration file count; run 400 → CASHIER_LICENSE_REQUIRED at line 57

[004] Fact: pgTAP runs locally; the smoke test passes on the PG 16 cluster (port 5432).
      Where: psql -d delwaqty_test -f /tmp/pgtap_smoke.sql
      Verified: 2026-12-07 on origin/master
      Check: psql -d delwaqty_test -f /tmp/pgtap_smoke.sql → output shows "ok 1 - smoke"

[005] Fact: Flutter and Dart are absent from this VM.
      Where: command -v flutter; command -v dart
      Verified: 2026-12-07 on origin/master
      Check: command -v flutter || echo MISSING

[006] Fact: GitHub access is via the shared account delwaqtyapp.
      Where: python3 ~/workspace/custom-connectors/custom.github/bin/gh.py GET /user
      Verified: 2026-12-07 on origin/master
      Check: gh.py GET /user → login delwaqtyapp

[007] Fact: Factory branch muse/factory holds the registry, queue, authority table, map, and checks.
      Where: docs/factory/
      Verified: 2026-12-07 on origin/master
      Check: git ls-tree -r --name-only muse/factory -- docs/factory/ docs/PROJECT_MAP.md

[008] Fact: The quarantine chain muse/quarantine-24 is one merge behind master with uncommitted static-fix changes.
      Where: git log muse/quarantine-24; git status in worktree delwaqty-quarantine-24
      Verified: 2026-12-07 on origin/master
      Check: git log --oneline -1 muse/quarantine-24; git status --short in the worktree

[009] Fact: The site tidy (nightly pass) rewrites MEMORY.md (site file) and does NOT touch repo files.
      Where: MEMORY.md on the site (banner: "a nightly pass keeps it tidy")
      Verified: 2026-12-07 on origin/master
      Check: git status in the repo shows only my commits; any tidy rewrite would appear in git log/diff
