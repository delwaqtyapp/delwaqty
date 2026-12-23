# Backup coverage, 6-9 December 2026

> **Written:** 2026-12-09, from the service, the commits, and the artefacts themselves.
> **Subject:** the nightly database backup, the pull request that removed it, and the
> replacement that did not work.
> **As of:** 2026-12-09. Everything below is that night's measurement. The epilogue at
> the end records what has changed since, and it is the only part of this document
> that speaks about today.

## Verdict

Between 6 December 15:24, when PR #980 merged, and 9 December 13:39, when the workflow's
first green run finished, this business had no restorable backup of its database. Not a
degraded one. None.

The protection was removed by a reviewed, GO'd, one-file pull request whose central
sentence named no artefact. A replacement was built the same night, eleven hours later,
and never worked. Nothing in this repository could have told anyone either of those
things.

## What was removed, and why the reason for removing it was real

PR #980, `ci(dump): the nightly dump stops scheduling itself`, merged 2026-12-06T15:24:37Z.
One file, +8/-2, the `schedule:` block deleted and `workflow_dispatch:` kept.

Its reason was a genuine defect and it is worth keeping in view: the job was gated on
`vars.BACKUP_ENABLED == 'true'`, and with the variable false a scheduled run skipped the
job and reported nothing. Seven nights of silent skips read exactly like seven nights of
successful backups to anyone reading the Actions tab. The pull request said so: "a
workflow that can only ever no-op is worse than no workflow."

Removing a signal that cannot see was the right call. The second half of the same body was
the problem:

> The dump itself has moved to the production migration lane, which already has pg_dump 17
> working and a verified read-only pooler login in its own sandbox.

That sentence named no bucket, no object and no date. It was checkable in one query and
nobody made it.

## What replaced it

The Supabase Storage bucket `db-backups` was created at 2026-12-07T02:15:51Z, eleven hours
after #980 merged. Its first object landed two seconds later. So the replacement was not
neglected: somebody built it that afternoon. It never worked.

Five artefacts exist under `prod/`, all `.tar.gz`:

| object | size | created | note |
| --- | --- | --- | --- |
| `UNRESTORABLE-delwaqty_prod_20261207T020003Z.tar.gz` | 9,096,544 | 12-07 02:15:53Z | renamed 12-08 03:06:25Z |
| `UNRESTORABLE-2026-12-07T162636Z.tar.gz` | 6,994,955 | 12-07 16:28:21Z | renamed 12-08 03:06:25Z |
| `UNRESTORABLE-2026-12-08T030500Z.tar.gz` (+ `.sha256`) | 8,517,916 | 12-08 03:05:47Z | renamed 12-08 06:05:18Z, checksum regenerated |
| `20261209T083417Z.tar.gz` (+ `.sha256`) | 8,518,539 | 12-09 08:40:42Z | clean |
| `20261209T110106Z.tar.gz` (+ `.sha256`) | 8,518,548 | 12-09 11:07:56Z | clean |

Three of the five were renamed `UNRESTORABLE` by whoever produced them, which is that
producer's own verdict on its own output, dated and visible in the object list.

The two that were not renamed are not database backups either. The newest was downloaded
and verified against its own checksum
(`59bda032e6acea91c3c80bffb8f5a19fc73daeb1d718b9d53d2739f7bad91fd1`). It contains 278
files: 246 `public.*` JSON/CSV row exports, 27 `auth.*` files, a manifest of per-table row
counts, and `migrations.json`. There is no DDL anywhere in it, and `migrations.json` holds
585 applied migrations of which 315 carry `statements: null`. It cannot rebuild a schema.
Its manifest records 585 migrations, which is the registry count before the 57 files
applied on the night of 9 December, so it also predates the largest schema change of that
night.

## What the schedule of what was left says

The five objects landed at 02:15, 16:28, 03:05, 08:34 and 11:07. There are 29 hours
between 12-08 03:05Z and 12-09 08:34Z, and nothing after 12-09 11:07Z.

Irregular times mean hand-run. A hand-run copy is not a backup, it is a habit.

## Why the repository could not tell anyone

- **No workflow, cron entry or `pg_cron` job runs a scheduled dump, and the tree carries two
  commands a workflow or a script runs that execute `pg_dump`, not one.** Command here means
  something that would execute `pg_dump`, as against a mention of the name:
  `supabase/harness/1264_rollback_proof.sh:62` and `.github/workflows/nightly-pg-dump.yml:319`.
  A third command exists that neither a workflow nor a script runs - a person runs it from the
  comment at `supabase/migrations/435_pharmacy_purge.sql:57`, a documented pre-flight added
  2026-11-24 - and it is that migration's comment rather than anything on a schedule.
  Everything else is prose about dumps. The counts are given with the command that produces
  them and are counted outside this document: `grep -rn pg_dump . --exclude-dir=.git
  --exclude=backup-coverage-finding.md | wc -l` returns 18, and `grep -rl` over the same
  arguments returns 5 files; the tree carries the name in 6 files once this one is counted.
  A total including this document is deliberately not printed, because this bullet names the
  command it is counting with, so a total would change whenever the sentence changed - which
  is what the earlier version of this bullet did: it said "the only invocation in the tree"
  while the next bullet named the workflow's dump, two answers to one question eight lines
  apart, and quoted 22, the count at master before this edit existed. The harness command is a schema-only dump of
  `public`, taken twice against the same database and diffed byte for byte to prove a rollback
  left the schema unchanged: it writes no archive, keeps nothing and restores nothing, so it is
  a proof step in a harness rather than a backup. The workflow one is the archive this
  document is about. The command for the scheduled question is
  `grep -rn 'pg_dump' --include='*.yml' .github/workflows/ | grep -v nightly-pg-dump.yml`,
  which returns nothing: no workflow, no cron entry and no `pg_cron` job invokes it. The
  first version of this paragraph claimed a plain `grep -rn pg_dump` returned zero hits
  anywhere, and that was false when it was written: `supabase/migrations/435_pharmacy_purge.sql:57`
  carries the hand-run command described above. The narrower claim is the one that was meant
  and the one that holds.
- **`db-backups` and `UNRESTORABLE` appear in no migration, script or application file.** They
  appear now in two workflows - the absence alarm that reads the bucket and the dump that writes
  it - both of which postdate this finding; when it was written they appeared nowhere.
- No script in the tree writes a `.tar.gz`.
- Production runs 11 `pg_cron` jobs. None of them is a backup.

So the writer was a script that exists outside the code, and the only record of its quality
is the rename it put on three of its own outputs.

## The workflow's own history, for the record

Workflow `433160142` has 13 runs in total.

- Seven scheduled runs, 11-28 to 12-05, every one `skipped` on the false gate.
- One scheduled run, 12-06 08:51Z, `failure` in 7 seconds: `SUPABASE_DB_URL secret is not set`.
- Five dispatches failing: 12-06 06:50Z, 12-08 03:00Z, 12-09 09:54Z (`permission denied for
  sequence commission_rates_id_seq`, as the `backup` role), 12-09 13:38Z (a bad edit).
- One dispatch green: 12-09 13:39:28Z, 5m6s, artefact 9,832,406 bytes.

Zero scheduled runs have ever succeeded. There was no scheduled run at all on 12-07, 12-08
or 12-09, because `dbc18606d` removed the cron at 12-06 16:48 EET and `227a18c1a` restored
it at 12-09 15:45 EET, inside PR #1440, after the green run it was waiting for.

The dump itself takes 4m30s of that 5m6s, against a 30-minute timeout. Speed was never the
problem, and the second destination added in #1440 costs 11 seconds.

## The rule this produces

> A pull request that removes a protection names the replacement artefact, its location,
> and the date it was last produced.

A gate cannot verify a claim about a system outside the repository, and trying would be
theatre. It can refuse a sentence a reader cannot check. That is the difference between a
claim and a reference, and a gate should only ever accept the second.

## The lesson, stated separately because it is not about backups

A pin on the members you know is not a guard against the member you do not.

The same shape appeared twice on the same night. `906`'s default-ACL assertion pinned a
fixed four-schema list and a total of 16, so production's missing schema read as a
privilege gap. Its replacement measured the schemas that exist and then asserted a fixed
count in each of them, which passes silently when a new schema arrives carrying the same
standard grants. In both cases the check could see the set it was written against and
could not see a change to the set itself.

## What is still unproven

The encrypted artefact has never been restored. It is encrypted to an age recipient whose
private half is offline with the owner, by design, and no restore has been run from it.

A backup that has never been restored is a file. A backup encrypted to a key nobody has
checked is a rumour. Until one artefact has been decrypted, restored into a database named
`postgres`, compared table by table against the counts captured at dump time, and made to
answer a money function, the nightly is a green run and not a backup.

## Epilogue: what has happened since 9 December

The cron came back at 12-09 15:45 EET (`227a18c1a`, inside #1440), and on 12-10 it was
replaced by four fires a night, `7,37 3,4 * * *`, merged as #1685. The workflow now has 34
runs in total, not 13. Twelve scheduled fires have produced runs since the restore: eleven
green, one red.

The red was 12-12 17:58Z, and it was not the dump. The step that failed is the one that
proves the dump opens and restores, and its log ends on `ERROR: operator class
"public.gin_trgm_ops" does not exist for access method "gin"` - a schema-qualified
extension opclass the restore target does not carry. The object was written; its proof was
not. It was re-covered by dispatch within five hours the same night: 22:07Z red, then
23:00Z and 23:09Z green.

So the sentence this document opens with is a statement about a three-day window that ended
on 9 December. It is not a statement about the backup today.

## What is kept, and for how long

This document records artefacts and dates but no retention, which is the number a reader is
most likely to get wrong. Today the workflow keeps the GitHub Actions artifact for **30
days** (`retention-days: 30`), and writes a second copy to the bucket as a per-day object
that nothing in the workflow prunes.

**The bucket object is the backup. The 30-day artifact is a convenience copy that expires.**
A reader who takes the 30 days as the backup's life would be wrong by the whole life of the
system.
