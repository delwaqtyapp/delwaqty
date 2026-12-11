# Backup watchdog

A Cloudflare Worker that stops a nightly dump from ageing out quietly when GitHub's scheduler
drops its fires. **Nothing here is deployed and no token has been created.** This page is the
deploy note: what it does, what it costs, what he has to do, and what it still cannot see.

## Why it exists

On 2026-12-11 four fires of `nightly-pg-dump.yml` were due by 04:07Z and none ran. The newest
dump was 2026-12-10T17:39Z, about ten hours old, and it was found only because someone asked.
The alarm that is supposed to catch this runs on the same scheduler as the dump, so a scheduler
outage silences both and looks like quiet.

This Worker is on a different scheduler. It asks one question every hour, from outside GitHub:
how old is the newest object under `db-backups/`.

## What it does

The rule is the `CFG` block at the top of `worker.js`:

- `dispatchAfterHours: 12` - older than this, it dispatches the dump workflow.
- `raiseAfterHours: 26` - older than this, it raises, and it keeps raising every hour until the
  age drops back under the line.

It raises in two other cases, because both mean nothing is going to make a new backup:

- the dispatch it just attempted did not return 204;
- the bucket cannot be read at all. It cannot tell fresh from stale in that state, so it acts as
  if stale, dispatches, and says so rather than passing quietly.

A raise writes a small JSON marker to `db-backups/_alarm/<timestamp>.json` in the same bucket.
That needs no token, so the marker still lands when the GitHub side is the thing that is broken.

The age is read from the dump's own stamp (`prod_<stamp>.dump.age`), not from the run's status,
so a green run that skipped the dump, or a run that hung, both show up as an old backup.

## The read-only mode

`GET /check` answers the freshness question with no credential at all:

```
$ curl -s https://delwaqty-backup-watchdog.<account>.workers.dev/check
{"now":"2026-12-11T06:25:00.000Z","newest_stamp":"20261211T041436Z","age_hours":2.17,
 "dispatch_after_hours":12,"raise_after_hours":26,"would":"none","last_alarm":null}
```

`would` is what the next tick will do: `none`, `dispatch`, or `dispatch+raise`. `last_alarm` is
the timestamp of the newest marker, so the last time it raised is visible without opening the
bucket.

An unreadable bucket returns **503**, never a 200 with a null age. That is the whole point: an
alarm that goes quiet when the thing it watches is unreachable is the failure being fixed here.

The route is unauthenticated and exposes only the newest stamp, its age and the last alarm time.
Add a shared secret in front of it if that is too much; it costs another line and a header check.

## What he has to do, and how long each step takes

The only thing to ask him for is the token.

| # | step | time |
| --- | --- | --- |
| 1 | Create a fine-grained PAT: github.com/settings/personal-access-tokens/new, repository access "only select repositories" -> `delwaqtyapp/delwaqty`, permission **Actions: Read and write**, expiry 90 days | 2-3 min |
| 2 | Authenticate wrangler: `npx wrangler login` (browser) or paste a Cloudflare API token | 1 min |
| 3 | `npx wrangler secret put GITHUB_TOKEN` and paste the PAT | 30 s |
| 4 | `npx wrangler deploy` from this directory | 1 min |
| 5 | `curl .../check` and read the age | 10 s |

**Honest total: five minutes if the PAT screen goes smoothly, ten if he has to work out which
permission is the right one.** The permission that matters is Actions write; a token with more
than that is a bigger key than the job needs.

Two things that can add a step: `workers.dev` may be disabled on the account, in which case the
Worker needs a route on a zone the account already serves, and the cron trigger is created by the
deploy in step 4, not before it.

The 90-day expiry is a recurring obligation. When the PAT expires the dispatch returns 401, the
Worker raises within the hour it next ticks, and the marker records the 401. That is visible, but
only if someone looks at the marker or the check route.

## What it costs and what it depends on

- **Cost: nothing.** One hourly cron is 24 invocations a day, and one bucket list per tick is
  about 720 Class A operations a month against a free allowance of a million. Cron triggers are
  included in the Workers free plan. No new vendor: Cloudflare already holds the only copy of the
  backups that survives the project.
- **Depends on:** the Cloudflare account and R2 (already dependencies), a GitHub PAT (new
  secret), and GitHub Actions being able to run the workflow at all.

## What it cannot see

- **It cannot tell a dispatch from a dump.** It dispatches and then waits for the age to drop. If
  Actions is broken in the way it was tonight, two jobs hung on two runners, the dispatch will
  succeed and no dump will appear, and the 26-hour rule is what raises. That is deliberate:
  age-based, not attempt-based.
- **When R2 is unreachable the marker cannot be written either.** The only record then is the
  Worker's invocation log, which nobody watches unless a Cloudflare notification is configured
  for it. This is the one channel with no independent path, and it is worth saying out loud
  rather than leaving as an assumption.
- **It does not make a dump readable.** The encryption recipient is a separate question: today
  every stored dump opens only for the holder of the owner key.
- **It does not prune.** Markers accumulate at one an hour while stale, roughly 24 a day during an
  outage. They are a few hundred bytes each, and the retention rule on `db-backups/` says do not
  prune.

## Credentials: what must be new, and what must not be reused

New, and the only thing he needs to supply: the fine-grained PAT in step 1.

Named and **not** acted on, so the choice stays his:

- **The repo-wide GitHub token already in use for this work.** Rejected. It carries write access
  across the repository; putting it inside an edge service to gain one workflow dispatch trades a
  narrow key for a wide one, and rotating it would break every other lane that uses it.
- **The R2 S3 access keys already in use.** Not needed at all. The Worker reaches the bucket
  through a binding, so it holds no S3 credential. Adding the keys would widen their exposure for
  no gain.
- **A GitHub App installation token instead of a PAT.** Better scoping and rotation, at the cost of
  creating and installing an App first, which is another five minutes and another thing for him
  to own. Worth it if he dislikes personal tokens that expire under his name.

## Tests

`node logic.test.mjs` runs 13 cases with a fake bucket and a stubbed GitHub: a fresh bucket does
nothing; 13 hours dispatches once and writes no marker; 27 hours dispatches and marks; an empty
bucket is stale rather than fresh; a failed dispatch raises even at 13 hours; an unreadable bucket
dispatches and marks, and throws when the dispatch fails too; `/check` returns 503 when the bucket
cannot be read and reports the age when it can.

Not tested: the Worker in Cloudflare's runtime, the R2 binding against the real bucket, and a real
dispatch. The first tick after a deploy is the test for those.
