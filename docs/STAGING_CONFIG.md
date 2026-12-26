# How a build gets its staging configuration

## The problem

`.env.staging` is gitignored (`.gitignore:50`) and is not in a clean clone, so a build from a
clean clone cannot authenticate against staging. That is not a mistake in the ignore list: real
credentials must not be committed, and a person handing credentials to a build is not a process.

The app already reads its configuration the right way. `AppConfig` and the platform config classes
read values through `String.fromEnvironment()`, and `docs/DECISION_LOG.md:360` records the rule:
secrets arrive by `--dart-define`, and a file is only the transport
(`--dart-define-from-file=.env.staging`). `.env.example` is the key skeleton and stays in the
repository. So nothing in the code has to change. What is missing is the step that produces the
file at build time from somewhere that is not the repository.

## The shape

Two ways to do it, and they differ in who can set the values rather than in the result:

1. **Repository secrets.** One secret per key (`STAGING_SUPABASE_URL`, ...), written into
   `.env.staging` by a step before the build, then passed with `--dart-define-from-file`. Simple,
   and every workflow can read them.

2. **A GitHub Environment named `staging`.** The same secrets, attached to the environment instead
   of the repository, so a job must name `environment: staging` to read them and the environment
   can carry its own protection rules (required reviewers, a deployment branch rule limited to
   `master`). This is the better shape for a pre-production target: the values are only reachable
   by a job that declares it is deploying to staging, and a pull request from a fork cannot reach
   them at all.

This document recommends (2), with (1) as the fallback if environment protection rules get in the
way of the nightly.

## The step, in either shape

```yaml
- name: Write the staging env file
  env:
    SUPABASE_URL: ${{ secrets.STAGING_SUPABASE_URL }}
    SUPABASE_ANON_KEY: ${{ secrets.STAGING_SUPABASE_ANON_KEY }}
    APP_ENV: staging
  run: |
    set -euo pipefail
    for v in SUPABASE_URL SUPABASE_ANON_KEY; do
      [ -n "${!v:-}" ] || { echo "::error::STAGING_$v is not set for the staging environment"; exit 1; }
    done
    umask 077
    cat > .env.staging <<EOF
    APP_ENV=staging
    SUPABASE_URL=$SUPABASE_URL
    SUPABASE_ANON_KEY=$SUPABASE_ANON_KEY
    EOF
- name: Build
  run: flutter build web --release --dart-define-from-file=.env.staging
- name: Remove the file
  if: always()
  run: rm -f .env.staging
```

Three properties worth keeping:

- the step **fails loudly when a key is missing**, instead of writing an empty value and letting
  `ConfigValidator` fail later with a message about the app rather than about the configuration;
- the file is written with `umask 077` and deleted in an `if: always()` step, so a failed build does
  not leave credentials on a runner that may be reused;
- the workflow declares `environment: staging`, so the values exist only for a job that says it is
  deploying to staging.

## What a developer sees when a key is missing

Verbatim, so it can be searched for at 11pm. With `STAGING_SUPABASE_URL` absent from the
environment, the step stops before the build and the job's log carries:

```
Run for v in SUPABASE_URL SUPABASE_ANON_KEY; do
  ...
::error::STAGING_SUPABASE_URL is not set for the staging environment
Error: Process completed with exit code 1.
```

The same line appears as an annotation on the pull request or run, and the build step never starts,
so no artifact is produced. The message names the secret to add and where it lives: the `staging`
environment, not the repository secrets, if the environment shape is the one in use.

If the file is written but a value is empty because a secret exists with an empty value, the
failure moves to `ConfigValidator` at runtime and reads as an app problem. That is why the check is
`[ -n "${!v:-}" ]` on the value and not on whether the secret is defined.

## What is needed from the owner

Only the account that administers the repository can do these, so they are the owner's call:

1. Create the GitHub Environment `staging` (Settings -> Environments -> New environment).
2. Add these secrets to it, values from the staging project:
   - `STAGING_SUPABASE_URL`
   - `STAGING_SUPABASE_ANON_KEY`
   - any further key `.env.example` lists that a staging build needs (Firebase, Maps, Paymob) -
     the list is in that file, and each one a build needs has to be named here before the build
     can pass `ConfigValidator`.
3. Optionally set a deployment branch rule so only `master` may deploy to it, and required
   reviewers if a staging deploy should be a deliberate act.

Until those exist, any staging build fails on configuration rather than on code, and that is the
correct failure: a build with no credentials should not quietly produce an artifact that cannot
authenticate.
