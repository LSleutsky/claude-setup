#!/usr/bin/env bash
# UserPromptSubmit hook: snapshot the repo's uncommitted state so stop-check.sh can measure only this turn's changes,
# whatever tool made them (Edit, Write, or a shell command). Stdout here is added to Claude's context, so it prints nothing.
# Snapshot lines: "added<TAB>removed<TAB>path" from git numstat for tracked files, "U<TAB>lines<TAB>path" for untracked ones.
set -u

input=$(cat)
session_id=""
cwd=""
if command -v jq >/dev/null 2>&1; then
  {
    IFS= read -r -d '' session_id || true
    IFS= read -r -d '' cwd || true
  } < <(jq -j '[(.session_id // ""), (.cwd // "")] | map(tostring + "\u0000") | add' <<<"$input" 2>/dev/null || true)
fi
project_dir="${CLAUDE_PROJECT_DIR:-$cwd}"
[ -n "$session_id" ] && [ -n "$project_dir" ] || exit 0

tmp="${TMPDIR:-/tmp}"
snapshot="$tmp/claude-turn-start-${session_id}"
baseline_diff="$tmp/claude-turn-diff-${session_id}"
rm -f "$snapshot" "$baseline_diff"
if root=$(git -C "$project_dir" rev-parse --show-toplevel 2>/dev/null); then
  {
    git -C "$root" -c core.quotepath=false -c diff.relative=false diff --no-ext-diff --no-textconv --no-color --numstat HEAD -- 2>/dev/null
    git -C "$root" ls-files --others --exclude-standard | while IFS= read -r path; do
      printf 'U\t%s\t%s\n' "$(grep -Ic '' "$root/$path" 2>/dev/null)" "$path"
    done
  } >"$snapshot"
  git -C "$root" -c core.quotepath=false -c diff.mnemonicPrefix=false -c diff.noprefix=false -c diff.relative=false diff --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ -U0 HEAD -- >"$baseline_diff" 2>/dev/null || true
fi
