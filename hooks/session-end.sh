#!/usr/bin/env bash
# SessionEnd hook: delete this session's temp tree (scratchpad, task output) and this repo's per-session files.
# With transcripts off, the retention sweep never reaches the temp tree, so this is the only thing that removes it.
set -u

input=$(cat)
session_id=""
scratchpad_dir=""
if command -v jq >/dev/null 2>&1; then
  {
    IFS= read -r -d '' session_id || true
    IFS= read -r -d '' scratchpad_dir || true
  } < <(jq -j '[(.session_id // ""), (.scratchpad_dir // "")] | map(tostring + "\u0000") | add' <<<"$input" 2>/dev/null || true)
fi
[ -n "$session_id" ] || exit 0

rm -f "${TMPDIR:-/tmp}"/claude-*-"${session_id}"
# Only two shapes earn an rm -rf. The documented one, <tmp>/claude-<uid>/<project>/<session>/scratchpad, loses its session directory.
# The one Claude Code 2.1.346 uses, <tmp>/claude-<uid>/s/<id>/scratchpad, loses that directory and <tmp>/claude-<uid>/<project>/<session>, which holds task output.
case "$scratchpad_dir" in
  */claude-*/*/"$session_id"/scratchpad) rm -rf "${scratchpad_dir%/scratchpad}" ;;
  */claude-*/s/*/scratchpad) rm -rf "${scratchpad_dir%/scratchpad}" "${scratchpad_dir%/s/*/scratchpad}"/*/"$session_id" ;;
esac
