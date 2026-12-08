# Coding rules: what the published sets cover, and what this repository needs

Status: research note, 8 December 2026. Read at `f54b5522a8ad55e29cac40bcefaf1c2799aa71a6`.

**This is not the rules.** The rules are the table in section 0 of `AGENTS.md`
(PR #1247). This file records why that table looks the way it does, so the next
agent does not have to redo the reading. Nothing here is a rule, and nothing
here should be cited as one.

## The finding

Six published rule sets were read. Every one of them governs the code: how it is
named, structured, tested, reviewed and committed.

Our failure mode is not in any of them. It is a false statement about the code
that survived every check, because the check was aimed at a different object:

- a pin measured 442's body while it meant 985's, twice, each time changed to
  match a run that was measuring the harness instead of the database (#1255);
- a backlog was reported as 92 migrations when three files sat above 1023 (#1247);
- three rollbacks shipped with a syntax error and nothing noticed, because
  nothing executed those files (613, 614, 615);
- a revoke landed a minute after a migration added policies that call the revoked
  function, and neither PR was wrong alone (880, 876).

The closest published rules are styleguide 9.2, show that a regression check
catches the bug, and Google's question in review, will the tests actually fail
when the code is broken. Both stop at tests. A rule for our class has to be
written here.

## What was read, and what each set is for

- **styleguide.fyi**, 59 rules in 12 sections, each with a reason, an
  avoid/prefer example and two reviewers' notes on its wording. A default set to
  edit, not to adopt: it calls itself proposed defaults and tells you to delete
  what you disagree with and enforce what a tool can check.
- **Google style guides.** Consistency, and they say so: conventions that are
  sometimes arbitrary, because a consistent codebase is easier to read. Their
  authority is that they are absolute and a formatter applies them.
- **Google code review guidance.** Code health over time, not correctness.
  Approve a change that definitely improves the codebase even if it is not
  perfect. Design is first in its list of what to look for.
- **NASA JPL Power of Ten.** Analysability. Ten rules for C, chosen so a tool can
  prove properties. Holzmann caps the set at ten on the argument that a small
  number means people will follow it.
- **MISRA C.** Compliance you can contract on. It separates rules from
  directives, marks each rule decidable or undecidable (28 of 143 are
  undecidable), and requires a deviation record for every violation.
- **Clean Code, The Pragmatic Programmer, A Philosophy of Software Design.**
  Teaching judgement. Two of the three disagree in public about method length.

None of it is an invention. Holzmann made the same argument in 2006: existing
guidelines have little effect because they rarely allow tool-based compliance
checks. MISRA put it in two words, rule against directive. Anthropic splits
every instruction into deterministic, where the harness enforces it, and
non-deterministic, where the model decides. Google suppresses any check that
cannot break the build and aims never to print a warning, because developers
ignore warnings.

## What we adopted

Two checks, both in `tool/`, both with a `--self-test` that fails on a broken
input, and each run in `ci.yml`.

- **`tool/check_rule_table.py`** refuses a row in section 0 of `AGENTS.md` that
  neither names a check in this repository, nor says NOT ENFORCED, nor names a
  check that fails outside this repository. It makes the rule the table is built on the first one that
  actually fails: a check line names something that fails, or says plainly that
  it is not enforced. It does not prove a named check bites; it proves the row names
  something.
- **`tool/check_self_test_coverage.py`** refuses a `tool/check_*.py` with no
  `--self-test`, and refuses a baselined file that has gained one, so the debt
  list only shrinks. It proves presence, not that a fixture bites.

## What we did not add, and why

One line each. A rule that cannot fail is a note, and the table forbids dressing it up.

- **Match the code around you** (styleguide 1.1). The authority here is the
  constitution, not the nearest pattern, and the surrounding code is where the
  bugs were. It hands an agent a licence to copy.
- **The five naming rules.** Two are checkable (`3.3`, `3.4`), three are
  judgement, and a naming rule that cannot fail is a note wearing a rule's
  clothes.
- **Ship the smallest diff** (2.1). A judgement as written; as a size threshold
  it fires on the correct change, which is a rule plus its check plus its
  baseline.
- **Keep change history out of comments** (8.2). Comments here carry dated
  incident references on purpose, because they record which failure a guard
  answers. That is evidence, not history.
- **Clean Code's function-length rule.** Contested in public by Ousterhout,
  measured to cost by Muratori. Not settled, so it cannot be a rule.
- **NASA's ten, wholesale.** Nine are C-specific. Rule 10, zero warnings at
  pedantic settings, transfers, and `flutter analyze` already is it.
- **MISRA's 143 rules.** Wrong language, and importing them is the long
  aspirational list this note argues against.
- **All 59 into `AGENTS.md`.** styleguide.fyi's own guidance says the full guide
  is 732 lines and to start smaller; the Claude Code documentation it cites says
  to target under 200 lines per file because longer files reduce adherence.
  `AGENTS.md` is already 215 lines.
- **Every file in `supabase/tests` named in a CI list.** Proposed, then found
  already built, and built better. `ci.yml` runs every `.sql` file under
  `supabase/tests` because it exists, with a reasoned exclusion table under a
  ceiling and a git enumeration of files in no bucket. Its own comment states
  the principle: a check that starts from the buckets cannot fail.

## The count

By a reading of the 59, not a tool count: 22 can be made to fail, 29 need a
reviewer, 8 cannot be checked at all. Nine rules is about right, and the number
is not the risk. On master two of the nine bite, two are written and waiting in
open PRs, and four have nothing. A status column reads as a caveat; a section
break reads as a boundary.

## Sources

- https://styleguide.fyi/rules and https://styleguide.fyi/styleguide.compact.md
- https://styleguide.fyi/agents
- https://google.github.io/styleguide/
- https://google.github.io/eng-practices/review/reviewer/standard.html
- https://google.github.io/eng-practices/review/reviewer/looking-for.html
- https://web.eecs.umich.edu/~imarkov/10rules.pdf (Holzmann, IEEE Computer, June 2006)
- https://www.misra.org.uk/app/uploads/2021/06/MISRA-Compliance-2020.pdf
- https://abseil.io/resources/swe-book/html/ch20.html
- https://agents.md/
- https://www.anthropic.com/engineering/claude-code-best-practices
- https://pragprog.com/tips/
- https://github.com/johnousterhout/aposd-vs-clean-code
- https://www.computerenhance.com/p/clean-code-horrible-performance
