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

1. Reproduce with one command you have run and can rerun, and show only the lines that prove it, or state precisely why you cannot. No fix without a reproduction or an explicit reason. If the bug is intermittent, make that command a loop long enough to fail almost every run, and use the same loop in step 7.
2. Read the trace or symptom and name the failing line. If there is no trace, name the boundary where the wrong value first appears.
3. Check whether a recent change above touched that path.
4. State one hypothesis for the root cause, in one sentence, before touching code.
5. Change one thing that tests the hypothesis. If it was wrong, say so and return to step 4. Never stack changes. After three wrong hypotheses, stop changing code: name the assumption they share and ask the user one question that would test it.
6. Fix the root cause, not the symptom. If the real fix is out of scope, say so and stop; do not patch around it.
7. Verify: the repo's lint and typecheck commands and the existing tests for the touched code pass (in one `runner` call), and the reproduction from step 1 no longer reproduces. State what ran and the result.
8. Reply with a one-line commit message that names the root cause, with the ticket id when one is known. `fix(auth): refresh token before expiry, not after (ABC-123)`.

Do not add logging that outlives the fix. Do not write new tests unless told to. Do not remove error handling to make something pass.
