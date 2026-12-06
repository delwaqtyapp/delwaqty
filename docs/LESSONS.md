# LESSONS.md — what we believed, and what was true

Each entry is one thing the team was sure of that was not so. Short on purpose: the value is in the shape of the mistake, so it can be recognized next time before it costs anything.

An entry that fixes something of this class lands with its fix. If a lane finds something believed and not true, the lesson ships in the same PR, or the fix is not finished.

---

## 1. The base-branch guard

**Believed:** every pull request was checked against its base branch before merge.

**True:** every run of it in the window was a startup failure, and no job ever started. The runs examined at 06:03:51Z on Dec 6 failed to compile: the file read `inputs.pr_number` under `pull_request_target`, where there is no inputs context, so the run stopped before any job existed. The job list looked healthy because nothing had ever reached the job list. What caused the other startup failures in the window is not established here, and this entry does not claim it.

**Found by** opening a run instead of a badge. The badge said the workflow existed; the run said no job had ever started, and its own error said why.

**The rule that would have caught it:** a check nobody has watched report on a real PR is not a check. Read one job log per workflow, once, and confirm the step ran. A file that reads correctly is not the check either: on this workflow the file was right on master and every run of it died before a job existed, so "the copy is there" and "the copy cannot start" have to be different answers.

---

## 2. The nightly backup

**Believed:** production was backed up every night.

**True:** seven runs, seven skips, no archive anywhere. When it finally ran for real it failed in two seconds, on two empty secrets, before `pg_dump` was ever called.

**Found by** reading the run history rather than the workflow file. The file was correct and had never done anything.

**The rule that would have caught it:** a scheduled job's evidence is an artifact, not a green run. Count the archives.

---

## 3. The pgTAP suite

**Believed:** 86 test files covered the schema.

**True:** they had never executed. The files were there, the assertions were written, and no run had ever invoked them.

**Found by** asking whether the job ran rather than whether it passed. The second question had a reassuring answer; the first one had none.

**The rule that would have caught it:** "passed" and "ran" are different questions, and "ran" comes first.

---

## 4. The contrast measurement

**Believed:** the glass card measured 6.39:1, with a 1.65:1 "before" behind it.

**True:** the test sampled a pixel out of an already-rendered card and counted the fill twice. The honest numbers are 4.87:1 at 65% and 6.80:1 at 75%.

**Found by** someone re-measuring from the artifact instead of trusting the number the test printed.

**The rule that would have caught it:** a measurement a second person cannot reproduce from the artifact is not evidence.

---

## 5. The stub that was easier than production

**Believed:** a fixture that inserted cleanly had been checked by the schema.

**True:** the local stub for `admin_management` was missing the `admin_management_no_self` check and the primary key on `admin_id`, so a fixture that set an admin's supervisor to himself went in without complaint and the hierarchy assertion resting on it was asserting nothing. In CI it failed on the constraint, which is the only reason anyone looked.

**Found by** the same test failing in CI and passing locally, which is a stub disagreeing with production rather than a flake.

**The rule that would have caught it:** a stub that is more permissive than production is a test that passes for a reason that does not exist. Fix the stub to refuse what production refuses, and the test then fails with the database's own error instead of an assertion written to agree with itself.

---

## Standing note

This file grows. It never gets tidied, and an entry is never removed, even when the code that caused it is gone: the point of an entry is the shape of the mistake, not the specific bug.
