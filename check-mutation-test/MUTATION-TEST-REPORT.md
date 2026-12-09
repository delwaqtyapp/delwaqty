# Mutation test for check-mockups.py — permanent, repeatable

Date: 2026-12-09 ~21:23 EET. Owed since 19:50/19:52.
Runner: `~/workspace/delwaqty-design-team/check-mockups.py` (1448 lines, not modified).
Test script: `mutation-test.py` in this folder — run it with one command:
`python3 mutation-test.py`.

## What this is

A mutation test re-introduces a defect on purpose and REQUIRES the test
to go red. A test whose failure you have never seen is indistinguishable
from a test that never ran. The one-off negative-control investigation
(`~/workspace/delwaqty-check-negctrl/`, 19:52–19:59 EET) showed the
checker catches two defects and misses one — but that was an
investigation, not a test. This folder makes it permanent: the three
deliberately broken renders live in `cases/`, and `mutation-test.py`
re-runs the checker on them and asserts it goes red.

The three mutation inputs are byte-identical copies of the negctrl
renders (md5 verified):
- `cases/a-fallback-font/03-home-failed.html` — md5 7d7fced7c11a45dead8eeb0b307735be
- `cases/b-overflow-320dp/03-home-failed.html` — md5 9b66b638e47201349cbb08980a71b14e
- `cases/c-order-id-leak/03-home-failed.html` — md5 96751b0749cd38816491b8dc4f90ecb7

Base render for all three: a copy of `03-home-failed.html` (a name in
`FETCHING_SCREENS`, so rule E applies normally).

## Run of 2026-12-09 ~21:23 EET — full output in full-run-output.txt

### (a) fallback font — CAUGHT (checker went red)

Defect introduced: the two Google Fonts links removed and
`font-family: 'Cairo', sans-serif` changed to `sans-serif` in the body.
The word `Cairo` does not appear in the file at all.

Runner's own output, verbatim (`outputs/a-fallback-font-run-output.txt`):
```
starting headless chrome (CDP, 320dp viewport) ...
rendering 03-home-failed.html ...
work dir kept at /home/hatch/workspace/delwaqty-check-mutation-test/tmp/mockup-check-w6i94l9x

== RESULT: 0 PASS (render) / 1 FAIL (render) / 1 total ==
03-home-failed.html              FAIL  D: body font-family does not contain Cairo: 'sans-serif'
```
Runner exit code: 1. Verdict: **CAUGHT** — the checker went red on the
deliberately broken render, as required.

Caveat (from the investigation, unchanged): D failed on the
font-family *name* condition only. The two render-based conditions
(`cairoCheck`, `widthDiffers`) passed on a mockup with no Cairo, because
Cairo is installed as a system font on this machine. The name check is
what caught it.

### (b) overflow at 320dp — CAUGHT (checker went red)

Defect introduced: a 400px-wide `<div>` (token colors `#5B3DF0` /
`#FFFFFF`) added as a direct child of `.phone`.

Runner's own output, verbatim (`outputs/b-overflow-320dp-run-output.txt`):
```
starting headless chrome (CDP, 320dp viewport) ...
rendering 03-home-failed.html ...
work dir kept at /home/hatch/workspace/delwaqty-check-mutation-test/tmp/mockup-check-630h__n9

== RESULT: 0 PASS (render) / 1 FAIL (render) / 1 total ==
03-home-failed.html              FAIL  F: content clipped by the phone's overflow (div.catstrip '🍔مطاعم\n    🛒بقالة\n    🥦خض' sw=271 cw=264; div.cat '🍔مطاعم' sw=52 cw=45; div.cat '🛒بقالة' sw=52 cw=45)
```
Runner exit code: 1. Verdict: **CAUGHT** — the checker went red on the
deliberately broken render, as required.

Caveat (from the investigation, unchanged): the failure message names
the wrong elements. The injected div is not in `clippedBy` (its
scrollWidth 400 equals its clientWidth 400); what grew was the phone's
scrollWidth. The check catches phone-level clipping, not the div itself.

### (c) order-id leak — KNOWN GAP (checker stayed green)

Defect introduced: a `<div>` containing
`أوردر #1025 — ID: 526 — busy_until: 2026-12-09T10:00:00Z`
(token colors) added as a direct child of `.phone`.

Runner's own output, verbatim (`outputs/c-order-id-leak-run-output.txt`):
```
starting headless chrome (CDP, 320dp viewport) ...
rendering 03-home-failed.html ...
work dir kept at /home/hatch/workspace/delwaqty-check-mutation-test/tmp/mockup-check-6_oyd7hx

== RESULT: 1 PASS (render) / 0 FAIL (render) / 1 total ==
03-home-failed.html              PASS  
```
Runner exit code: 0. Verdict: **KNOWN GAP** — the checker stayed green
on a render that leaks an order number and an internal ID. It has no
order-id condition (zero lines in `evaluate()` A–J search for one).
This is the documented hole, not a pass. For this defect the checker
says "the file opened and rendered clean," not "the screen is sound."

## Summary

- Mutations caught by the checker: **2 / 2** (a, b).
- Order-id leak: **KNOWN GAP** — the check does not catch it.
- Mutation test result: **PASS** (exit 0) — the checker goes red on the
  two defects it is supposed to catch; the order-id gap is documented,
  not hidden. If (a) or (b) ever stays green, the mutation test FAILS
  (exit 1) — that means the CHECK is broken, not the screen. If (c)
  ever goes red, the script reports GAP CLOSED and the KNOWN GAP line
  gets deleted.

## Environment notes (recorded so the next run is not a mystery)

- Chrome was absent after the 20:09 EET reboot; reinstalled from
  `~/workspace/zizo-company/google-chrome-stable_current_amd64.deb`
  (159.0.8154.58) before this run.
- `PYTHONNOUSERSITE=1` is set in this environment, which disables the
  user site-packages where websocket-client 1.9.2 lives. The mutation
  script puts `~/.local/lib/python3.12/site-packages` on PYTHONPATH
  when it invokes the checker. If that path moves, update USER_SITE
  in `mutation-test.py`.
- TMPDIR is set to this folder's `tmp/` so the checker's work dirs do
  not fill /tmp (tmpfs, 512M). Each case gets its own free CDP port,
  so a run never silently attaches to another Chrome's tab.
- `check-mockups.py` was NOT modified by this task.
