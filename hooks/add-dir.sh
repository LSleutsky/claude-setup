#!/usr/bin/env bash
# DirectoryAdded hook (/add-dir): records the directory so file-guard.sh allows writes there for the rest of this session.
set -u

input=$(cat)
session_id=""
directory=""
if command -v jq >/dev/null 2>&1; then
  {
    IFS= read -r -d '' session_id || true
    IFS= read -r -d '' directory || true
  } < <(jq -j '[(.session_id // ""), (.directory // "")] | map(tostring + "\u0000") | add' <<<"$input" 2>/dev/null || true)
fi
[ -n "$session_id" ] && [ -n "$directory" ] || exit 0

printf '%s\n' "$directory" >>"${TMPDIR:-/tmp}/claude-write-allow-${session_id}"
