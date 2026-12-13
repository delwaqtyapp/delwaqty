# Backup run book: the owner's check that a stored dump opens

The nightly production dump is encrypted with `age` to the owner's public key,
`age1tzgt5uaf49d4j4e7y0tfsyr6ttpdlcm6mk25u0q5p4h52zakjaqqurdfcp` (pinned as `AGE_RECIPIENT` in
`.github/workflows/nightly-pg-dump.yml`). The private half lives only with the owner. No CI job, no
secret and no environment holds it, so **no job can open a stored dump**. "Nightly dumps exist" is
therefore not "recovery is proven". This page is how the owner checks one dump, on his own device,
without the private key going anywhere.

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
git clone https://github.com/delwaqtyapp/delwaqty
cd delwaqty                    # the script lives inside the checkout, so enter it first
bash tool/owner_dump_check.sh /path/to/folder-with-the-three-files /path/to/your-age-key.txt
```

Paths for the folder and the key can be relative to where you run the command; the script resolves
the key before it changes directory, so `~/age-key.txt` and `../downloads` both work.

It does, in order:

1. Derives the public key from your key file and requires it to equal the pinned owner key.
2. Checks the ciphertext against the sha256 recorded at dump time.
3. Decrypts the dump and the counts file, checks the pg_dump header, and prints the plaintext
   sha256 and the table and row totals.
4. If a PostgreSQL 17 `pg_restore` is present, three checks that fail independently:
   - it lists the archive (`pg_restore --list`);
   - it reads every data block through to the end (`pg_restore --file=/dev/null`), which is what a
     truncated or corrupt download fails, and which the listing alone does not catch;
   - it compares the tables the archive holds data for against the tables the counts file names,
     **by name**, and prints every table that is in one and not the other. Comparing the two
     numbers instead would pass an archive that dropped one table and gained another.

   It does not compare row counts inside the archive. That needs a restore.

Send back the whole output. The last line is `RESULT: PASS ...` or `RESULT: FAIL - <reason>`.

### The same check as one line, without a checkout

This does steps 2 and 3 only (no key-vs-pinned check, no parse, no table comparison):

```
cd ~/Downloads/prod-dump-encrypted && K=~/age-key.txt && S=prod_20261210T035734Z && H=$(command -v sha256sum || echo "shasum -a 256") && T=$(mktemp "${TMPDIR:-/tmp}/owner-dump-check.XXXXXX") && $H -c $S.sha256 && age -d -i "$K" -o "$T" $S.dump.age 2>/dev/null && [ "$(head -c 5 "$T")" = PGDMP ] && echo "dump: decrypted $(wc -c < "$T" | tr -d ' ') bytes, pg_dump header OK, plaintext sha256 $($H < "$T" | cut -d' ' -f1)" && age -d -i "$K" $S.counts.age 2>/dev/null | awk -F'\t' '{n++; s+=$2} END {if (n<1) exit 1; print "counts: " n " tables, " s " rows"}' && echo "RESULT: PASS" || echo "RESULT: FAIL - stop at the line above"; rm -f "$T"
```

Change `S=` to the stamp of the dump you are checking.

## If the check is interrupted

The script decrypts into one directory under `$TMPDIR` and names it in its first line, for example
`temp files for this run: /tmp/owner-dump-check.MQuFQ6 (removed when the script exits)`. It removes
that directory when it exits, including on Ctrl-C, a closed terminal and a `SIGTERM`; all three are
tested. Only a `kill -9`, a crash or a power loss can leave plaintext behind. If the run ends
without a `RESULT:` line, remove it:

```
rm -rf "${TMPDIR:-/tmp}"/owner-dump-check.*
```

The one-line variant above keeps its temp file the same way and removes it only if it reaches its
last command, so an interrupted one-liner leaves one file matching that pattern too.

## What a pass proves

- The key file you hold is the private half of the pinned owner key (step 1).
- The object is the one that was written, byte for byte (the sha256 match).
- The dump decrypts with your key. Only a holder of the matching key can get past that line, so this
  proves the key and the ciphertext together.
- With a PostgreSQL 17 `pg_restore`: the archive lists, every data block reads through to the end,
  and the tables it holds data for are exactly the tables the counts file names, compared by name.
  Row counts inside the archive are not compared.

## What it does not prove

- **It is not a restore.** Nothing was loaded into a database. A restore needs a PostgreSQL 17
  target that ships the extensions (`pg_cron` only installs in a database named `postgres`), and
  the dump carries only the `public` schema (no `auth` users, no migration registry, no Storage
  files). See the header of `nightly-pg-dump.yml`.
- It does not show the data is correct. The manifest and the archive agree on which tables exist and
  the archive reads end to end, but no row count inside the archive is compared to the manifest, and
  nothing was loaded into a database.
- One pass says nothing about another dump. Each dump is its own test.
- It shows the key exists today, not that it will exist when it is needed. Keep a second copy
  somewhere other than the device it was made on.
- The pasted output is the owner's statement. Nobody else holds the plaintext to compare its hash to.

## What the pipeline does and does not do

The nightly workflow does not prove a restore. As of master `2bdc46bf`, `nightly-pg-dump.yml` dumps
`public`, writes a counts file, encrypts both to the pinned recipient, uploads the artifact and
copies it to R2 with the object sizes checked on the far side. It never loads the dump into a
database, and no job holds a key that could decrypt one. **Nothing in this repository has ever
restored a stored dump.**

A restore drill is still owed, and this page does not stand in for one: a database that is not
production, the dump restored into it, row counts compared per table against the source, and the
date written down. It needs the key, so it needs the person who holds it.

## If you no longer have the key

**This is the case where the honest answer is that we have no backup.** Every stored dump written
under the pinned owner key is unreadable, permanently: `age` has no recovery or escrow. Those files
are not backups. Production then has no restorable backup, and it stays that way every night until a
dump is written under a key that a person retains. The fix is a new recipient pinned in the workflow whose private half is held by a person (ideally two people, each
with their own key, so any one can open a dump). Do not put a standing decrypt key into GitHub
unless that is chosen deliberately: whoever can run a job there can then read all of production.

## After a key rotation

The check compares your key against a public key pinned in the script
(`age1tzgt5uaf49d4j4e7y0tfsyr6ttpdlcm6mk25u0q5p4h52zakjaqqurdfcp`). When the workflow's recipient
changes, dumps written after that are encrypted to the new key and the check refuses them until it
knows about it. Set the pin to the new public key for that run:

```
PINNED_OWNER_RECIPIENT=age1... bash tool/owner_dump_check.sh <folder> <key>
```

Keep the old private key for as long as dumps written under it are kept. Each stored dump opens
only with the key it was encrypted to.
