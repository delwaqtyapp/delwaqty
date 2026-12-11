# security-substitute: work in progress, NOT green, NOT pushed

Worktree: /tmp/wgm (base 58cef3b12). Files changed: tool/lanes.txt, tool/merge_gate.sh.

## Done
- tool/lanes.txt: [section: security-substitute] with `code reviewer`, and the comment explaining
  why it is accepted only when the producing lane is the security lane.
- merge_gate.sh: marker validation and lane_section_entries accept the new marker; security_substitute()
  refuses on zero entries, on more than one, and on an entry that is not a registered approver;
  gate()'s money branch accepts the substitute ONLY when the producer is the security lane and
  prints "SECURITY APPROVAL BY SUBSTITUTE: producer ..., approved by ... (registered in
  tool/lanes.txt as security-substitute)". Mutants substitute_ignored / substitute_always are wired
  into the branch condition but have no cases yet.
- Trap 1 honoured: the substitute is read through lane_section_entries -> LANE_LIST, the file beside
  the script, i.e. the BASE commit's tree.

## State
Self-test: 118 passed, 2 failed.

## Diagnosis of the two failures (not yet acted on)
Cases `h` and `i` in self_test are the OLD rule's fixtures:
  h "security produced it, nobody signs as security" -> expects refusal containing
    "APPROVED BY: security reviewer"
  i "security produced it, and signs its own security verdict" -> same expectation
Under the new rule the fixture in `h` is exactly spec case (a): the producer IS the security lane and
`code reviewer` signed, so the substitute is accepted and the refusal text is gone by design. The
cases are pinning the behaviour the spec removes. They must be re-cut as:
  (a) security-authored money change + substitute GO + one other lane -> PASS, output carries the
      SECURITY APPROVAL BY SUBSTITUTE line naming both (this is `h`'s fixture);
  (b) the same fixture with the producer set to a different lane -> REFUSE (the substitute must not
      count for an ordinary producer);
  (c) an unregistered name in [section: security-substitute] -> REFUSE the run.
Mutants: substitute_ignored must kill (a); substitute_always must kill (b).
Also extend the "unknown marker refuses" case so security-substitute is a known marker and a typo of
it is still a refusal.

## Do not
Do not push this tree until (a)/(b)/(c) pass and both mutants are seen to kill.

## ANSWERED: which of the two it is
Ran the suite and grepped its output. The substitute line appears EXACTLY twice, both times as:

  SECURITY APPROVAL BY SUBSTITUTE: producer security reviewer, approved by code reviewer
  (registered in tool/lanes.txt as security-substitute)

So in both failing fixtures the producing lane IS the security lane and `code reviewer` IS one of the
approvers. That is spec case (a), firing correctly. **The refusal text moved because the security
requirement is now satisfied; the exit code is unchanged at 2 because the fixture fails on something
else.** It is the second possibility: the message moved, the code did not break.

What this does NOT prove: that the substitute is refused for an ordinary producer. That is case (b)
and it is still unwritten, and it is the case that matters.
