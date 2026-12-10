# Backup run book: the owner's check that a stored dump opens

The nightly production dump is encrypted with `age` to the owner's public key,
`age1tzgt5uaf49d4j4e7y0tfsyr6ttpdlcm6mk25u0q5p4h52zakjaqqurdfcp` (pinned as `AGE_RECIPIENT` in
`.github/workflows/nightly-pg-dump.yml`). The private half lives only with the owner. No CI job, no
secret and no environment holds it, so **no job can open a stored dump**. "Nightly dumps exist" is
therefore not "recovery is proven". This page is how the owner proves it for one dump, on his own
device, without the private key going anywhere.

**Never send, paste, commit or upload the private key.** Not to chat, not to an agent, not to a
GitHub secret. Everything below runs on the owner's own machine and prints no part of the key. What
is sent back is the script's output.

## What you need

- `age` installed (`brew install age`, or your package manager, or the release page).
- Your age private key file (the file `age-keygen` wrote when the key was made).
- One stored dump, as three files in one folder: `prod_<stamp>.dump.age`, `prod_<stamp>.counts.age`
  and `prod_<stamp>.sha256`. Get them either way:
  - the artifact `prod-dump-encrypted` of a dump run (GitHub, Actions, the run, Artifacts;
    sign-in needed; artifacts expire after 30 days), then unzip it; or
  - the three objects under `db-backups/<stamp>/` in the Cloudflare R2 backup bucket,
    from your Cloudflare dashboard.
- Optional, for the parse check: `pg_restore` from a **PostgreSQL 17** client (`brew install libpq`
  and put it on your PATH). Without it, the check still proves the key and the ciphertext.

## Step 1 and step 2, with the script

```
git clone https://github.com/delwaqtyapp/delwaqty   # or any checkout that has tool/owner_dump_check.sh
bash tool/owner_dump_check.sh /path/to/folder-with-the-three-files /path/to/your-age-key.txt
```

It does, in order:

1. Derives the public key from your key file and requires it to equal the pinned owner key.
2. Checks the ciphertext against the sha256 recorded at dump time.
3. Decrypts the dump and the counts file, checks the pg_dump header, and prints the plaintext
   sha256 and the table and row totals.
4. If a PostgreSQL 17 `pg_restore` is present: parses the archive and requires data for every table
   the counts file lists.

Send back the whole output. The last line is `RESULT: PASS ...` or `RESULT: FAIL - <reason>`.

### The same check as one line, without a checkout

This does steps 2 and 3 only (no key-vs-pinned check, no parse):

```
cd ~/Downloads/prod-dump-encrypted && K=~/age-key.txt && S=prod_20261210T035734Z && H=$(command -v sha256sum || echo "shasum -a 256") && T=$(mktemp) && $H -c $S.sha256 && age -d -i "$K" -o "$T" $S.dump.age 2>/dev/null && [ "$(head -c 5 "$T")" = PGDMP ] && echo "dump: decrypted $(wc -c < "$T" | tr -d ' ') bytes, pg_dump header OK, plaintext sha256 $($H < "$T" | cut -d' ' -f1)" && age -d -i "$K" $S.counts.age 2>/dev/null | awk -F'\t' '{n++; s+=$2} END {if (n<1) exit 1; print "counts: " n " tables, " s " rows"}' && echo "RESULT: PASS" || echo "RESULT: FAIL - stop at the line above"; rm -f "$T"
```

Change `S=` to the stamp of the dump you are checking.

## What a pass proves

- The key file you hold is the private half of the pinned owner key (step 1).
- The object is the one that was written, byte for byte (the sha256 match).
- The dump decrypts with your key. Only a holder of the matching key can get past that line, so this
  proves the key and the ciphertext together.
- With a PostgreSQL 17 `pg_restore`: the archive parses and has data for every table in the counts
  file.

## What it does not prove

- **It is not a restore.** Nothing was loaded into a database. A restore needs a PostgreSQL 17
  target that ships the extensions (`pg_cron` only installs in a database named `postgres`), and
  the dump carries only the `public` schema (no `auth` users, no migration registry, no Storage
  files). See the header of `nightly-pg-dump.yml`.
- It does not show the data is correct, only that it is all there against the dump's own manifest.
- One pass says nothing about another dump. Each dump is its own test.
- It shows the key exists today, not that it will exist when it is needed. Keep a second copy
  somewhere other than the device it was made on.
- The pasted output is the owner's statement. Nobody else holds the plaintext to compare its hash to.

## If you no longer have the key

**This is the case where the honest answer is that we have no backup.** Every stored dump written
under the pinned owner key is unreadable, permanently: `age` has no recovery or escrow. Those files
are not backups. Production then has no restorable backup, and every
night that continues until a dump is written under a key that a person retains. The fix is a new
recipient pinned in the workflow whose private half is held by a person (ideally two people, each
with their own key, so any one can open a dump). Do not put a standing decrypt key into GitHub
unless that is chosen deliberately: whoever can run a job there can then read all of production.

The nightly workflow's restore proof (the per-run key) shows that each night's pipeline works. It
does not make any stored dump readable by anyone but the holder of a retained key.
