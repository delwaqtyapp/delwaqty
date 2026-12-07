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

[001] Fact: Master head is a2e9f2f0 after #1224 merged on head ba39e714.
      Where: git log origin/master
      Verified on: a2e9f2f0
      Check: git log --oneline -1 origin/master → a2e9f2f0

[002] Fact: The quarantine table has 24 entries and QUARANTINE_CEILING=24.
      Where: .github/workflows/ci.yml:551
      Verified on: a2e9f2f0
      Check: grep -c 'supabase/tests/.*|.*|.*|' .github/workflows/ci.yml → 24

[003] Fact: The local pgTAP pipeline needs PG 17; 437 migrations apply on delwaqty_q1 (port 5434); file 400 failure reproduced.
      Where: QUARANTINE_PIPELINE.md in worktree delwaqty-quarantine-24 (recipe; not yet in repo)
      Verified on: 0e3f6f3a (migration set identical on a2e9f2f0 — #1224 touched no migrations)
      Check: registry count 437 on delwaqty_q1; run 400 → CASHIER_LICENSE_REQUIRED at line 57

[004] Fact: pgTAP 1.3 runs locally (smoke test passed).
      Where: psql -d delwaqty_test -f /tmp/pgtap_smoke.sql (PG 16, port 5432)
      Verified on: 0e3f6f3a
      Check: output shows "ok 1 - smoke"; pgtap version 1.3

[005] Fact: Flutter and Dart are NOT installed in this VM.
      Where: command -v flutter; command -v dart
      Verified on: a2e9f2f0
      Check: command -v flutter || echo MISSING → MISSING

[006] Fact: GitHub access is via the shared account delwaqtyapp (id 299801076).
      Where: python3 ~/workspace/custom-connectors/custom.github/bin/gh.py GET /user
      Verified on: a2e9f2f0
      Check: gh.py GET /user → login delwaqtyapp, id 299801076

[007] Fact: Factory branch muse/factory holds the registry, queue, and authority table.
      Where: docs/factory/REGISTRY.md, docs/factory/QUEUE.md, docs/factory/AUTHORITY.md
      Verified on: 984e1aed
      Check: git log --oneline -1 muse/factory → 984e1aed

[008] Fact: The quarantine chain muse/quarantine-24 is on 0e3f6f3a (one merge behind master) with uncommitted static-fix changes.
      Where: git log muse/quarantine-24; git status in worktree delwaqty-quarantine-24
      Verified on: a2e9f2f0
      Check: git log --oneline -1 muse/quarantine-24 → 0e3f6f3a

[009] Fact: The site tidy (nightly pass) rewrites MEMORY.md (site file) and does NOT touch repo files.
      Where: MEMORY.md on the site (banner: "a nightly pass keeps it tidy")
      Verified on: a2e9f2f0
      Check: git status in the repo shows only my commits; any tidy rewrite would appear in git log/diff
