---
name: debug
description: Fix a bug by sequence, not by guessing. Manual only.
disable-model-invocation: true
effort: high
argument-hint: <the symptom, with the trace or the file if known>
---

Bug:

$ARGUMENTS

Recent changes: !`git log --oneline -10`

Sequence. Do not skip a step or reorder them.

1. Reproduce with one fast, deterministic command you have run and can rerun, and show only the lines that prove it, or state precisely why you cannot. No fix without a reproduction or an explicit reason. If the bug is intermittent, make that command a loop long enough to fail almost every run, and use the same loop in step 7. For performance regressions, capture a measured baseline (timing harness, profiler, or query plan) before touching code.
2. Minimize the reproduction to the smallest input, caller, and config where every remaining piece is load-bearing, then read the trace or symptom and name the failing line (or the boundary where the wrong value first appears).
3. Check whether a recent change above touched that path.
4. State 2 to 3 ranked, falsifiable hypotheses before touching code ("if X is the cause, changing Y produces Z"), then test the top one first.
5. Change one thing that tests the active hypothesis. If you add temporary instrumentation, tag every log line with a unique token like `[DEBUG-xxxx]` so cleanup is a single grep. If the hypothesis was wrong, say so and return to step 4. Never stack changes. After three wrong hypotheses, stop changing code: name the assumption they share and ask the user one question that would test it.
6. Follow the global verification rule before fixing the root cause. Use the minimized reproduction for the regression test when applicable. If the real fix is out of scope, say so and stop; do not patch around it.
7. Verify: remove all `[DEBUG-...]` instrumentation (grep to confirm zero remain), run the repo's lint and typecheck commands and the existing tests for the touched code (in one `runner` call), and confirm the original un-minimized reproduction from step 1 no longer reproduces. If a regression test is due and no clean public seam exists to test the bug without mocking internals, report that missing seam explicitly instead of writing a coupled test. State what ran and the result.
8. Reply with a one-line commit message that names the root cause, with the ticket id when one is known. `fix(auth): refresh token before expiry, not after (ABC-123)`.

Do not leave temporary logging behind. Do not remove error handling to make something pass.
