#!/usr/bin/env bash
# PreCompact hook, manual and automatic: stdout becomes the instructions for the compaction summary.
# Git state is read here so the summary carries facts, not a recollection of them.
set -u

cat <<'INSTRUCTIONS'
The next turn continues this work from the summary alone. Keep it exact over short.

Keep verbatim, under these headings:
- Task: the request or acceptance criteria as they stand now, every mid-session change included, and the ticket id.
- Plan: the approved plan and its `Not doing:` line, each phase marked done, in progress, or not started. Say so if it was not approved.
- Decisions: every decision, correction, and constraint the user gave, with its reason.
- Contracts: every schema, API shape, and type the remaining work depends on, and which are unconfirmed.
- Invariants: every invariant that must hold across states, retries, concurrency, or partial failure.
- Open: unanswered questions, review items not yet applied or declined, and what waits on another repo.
- Next action: the exact file, change, and check.

Keep in one line each: files changed and what changed in them, commands run with their real result, approaches that failed and why, and `path:line` for code the next action needs.

Drop file contents, command output, exploration that led nowhere, and anything from `CLAUDE.md`, rule files, or permission settings, which reload on their own.

Never fill a gap. Mark work as done only when this conversation shows it done, and as verified only when a check ran and passed; otherwise write `not verified`. Write `unknown` for anything the conversation does not settle. End with: "Read a file again before editing it or stating what it contains."
INSTRUCTIONS

root=$(git -C "${CLAUDE_PROJECT_DIR:-$PWD}" rev-parse --show-toplevel 2>/dev/null) || exit 0
printf '\nGit state now. Copy it into the summary; it overrides the conversation:\n'
printf 'Repo: %s\nBranch: %s\nHEAD: %s\nUncommitted:\n' "$root" "$(git -C "$root" branch --show-current)" "$(git -C "$root" log -1 --format='%h %s' 2>/dev/null)"
git -C "$root" status --short | head -n 40
exit 0
