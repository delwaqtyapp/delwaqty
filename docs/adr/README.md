# Architecture Decision Records (ADRs)

## Where decisions live

- **ADRs 1–168** live in the frozen archive `docs/DECISION_LOG.md`.
  That file is **frozen**: no appends, no edits. Its line numbers no
  longer shift, so references to it are stable.
- **ADR 169 onward** live here, **one file per decision**:
  `docs/adr/ADR-NNN.md`.

## Filename rule (strict — this is what makes a same-number claim loud)

- Bare number only: `ADR-156.md`.
- Uppercase `ADR`, no leading zeros (`ADR-156.md`, never `ADR-0156.md`),
  no title suffix (never `ADR-156-some-title.md`), lowercase `.md`.
- The first line of the file MUST be `## ADR-NNN: <title>` with the
  same number as the filename.
- Two PRs claiming the same number then produce an **add/add conflict
  on the same path** — loud and blocking, never a silent duplicate.
  The Review Guard also scans open PRs' new files for the number
  (Gate 1), so the conflict should never reach the merge.

## How to record a new decision

1. The Review Guard assigns the number at Gate 1 (max ADR on live
   master + 1, skipping numbers already claimed by open PRs).
   Never pick a number yourself from memory or a file.
2. Create `docs/adr/ADR-NNN.md` with this shape:

```markdown
## ADR-NNN: <short title>

**Date:** YYYY-MM-DD
**Status:** Accepted
**Deciders:** <who decided>

### Context
<the situation and the forces at play>

### Decision
<what was decided>

### Rationale
<why this, not the alternatives>

### Consequences
<what follows, including what this does NOT fix>
```

3. If the decision supersedes or amends an older one, add a line
   right after the heading:
   `Supersedes: ADR-0XX` or `Amends: ADR-0XX`.
4. Never edit an ADR file after it merges. A change of mind is a
   NEW ADR that supersedes the old one.

## Allocation rules stop at 168

A team allocation rule — a batch of numbers assigned in advance, or "first to
merge wins" — applies only to the range this convention numbers: 169 and up.
It confers nothing inside 1–168. A number in the archive's range is not a
number to arbitrate: a new decision cannot use it at all, whoever wins a race
for it. The ADR takes the next free number at or above 169 as Gate 1 assigns
it, and the allocation's own mechanics (assign at Gate 1, first to merge wins,
the loser renumbers at rebuild) apply to that range.

This paragraph is here because ADR-159 was drafted from a team allocation that
named 156–164, was renumbered twice, and landed on a number the freeze had
already removed from circulation. The freeze was stated below; what was missing
was that an allocation cannot reach past it.

## Correcting the frozen archive (ADRs 1–168)

Never edit `docs/DECISION_LOG.md`. A correction is a new ADR file
here that states `Supersedes: ADR-0XX` (or `Amends: ADR-0XX`).
Narrow exceptions, both logged in the Review Guard log:
- the one-time freeze-banner insertion (this change itself);
- security redaction of a leaked secret, by the security track only
  (deletion/redaction of the secret string, nothing else).

The archive's pre-existing defects (duplicate headings for ADR-017,
034, 040, 041, 042, 132, 133; gaps at 024, 025, 074, 140, 143, 145)
are preserved as-is — the freeze does not rewrite history.

## The index

The index is **generated, never hand-edited**:

```sh
python3 tool/adr_tools.py index --dir docs/adr
```

It is generated at read time and **not committed** — a committed
index regenerated per PR would reintroduce the shared-file collision
this convention removes. The generator sorts ADR numbers numerically
(ADR-100 after ADR-99, not before) and validates the filename rule,
the heading/filename match, and duplicate numbers.

## Enforcement

- CI workflow `.github/workflows/adr-convention.yml` fails any PR
  that modifies `docs/DECISION_LOG.md` beyond the one-time banner,
  or adds a `docs/adr/` file breaking the filename/heading rule.
- The Review Guard owns this convention, the generator
  (`tool/adr_tools.py`), and the numbering check (Gate 1).
- What this does NOT fix: the `ci.yml` pgTAP tail collision
  (separate fix owed) and the same-number race between open PRs
  (policed by the Guard's claim scan, not by filenames alone).
