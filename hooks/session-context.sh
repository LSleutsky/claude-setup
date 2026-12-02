#!/usr/bin/env bash
# SessionStart hook: plain stdout here is added to Claude's context.
# Per-repo files are keyed by hooks/repo-key.sh (origin repo name, else folder name):
#
#   ~/.claude/context/<key>.md   state, written by /map and /note (injected whole)
#
# Framework rules come from stack-rules.sh, registered as its own SessionStart hook so each output has its own 10,000-character budget.
set -u

[ -n "${CLAUDE_PROJECT_DIR:-}" ] || exit 0
repo_key=$("$HOME/.claude/hooks/repo-key.sh")

context="$HOME/.claude/context/${repo_key}.md"
if [ -f "$context" ]; then
  printf 'Project context for %s:\n' "$repo_key"
  cat "$context"
  printf '\n'
fi
