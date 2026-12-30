#!/usr/bin/env bash
# Appends each of Claude's replies to `Tickets/<ticket id>/Log YYYY-MM-DD.md`. The ticket id comes from the branch name.
# The `Tickets` folder is the entry with that name in `permissions.additionalDirectories` of the main checkout's
# `.claude/settings.local.json`, so subfolders and worktrees share it. Other entries are ignored.
# Without that entry, a ticket id, or exactly one existing ticket folder it does nothing. It only ever appends to that one note.
#   Stop            logs the reply that ends the turn, even when stop-check.sh then blocks it.
#   MessageDisplay  keeps this turn's messages in a temp file, because Stop never sees text written before a tool call
#                   and `CLAUDE_CODE_SKIP_PROMPT_HISTORY` leaves no transcript to read it from.
#   PreToolUse      (reviewer launch only) logs the newest of them, which holds the summary written before the review.
set -u

input=$(cat)
command -v jq >/dev/null 2>&1 || exit 0
{
  IFS= read -r -d '' event
  IFS= read -r -d '' session_id
  IFS= read -r -d '' prompt_id
  IFS= read -r -d '' cwd
  IFS= read -r -d '' agent
  IFS= read -r -d '' text
} < <(jq -j '[.hook_event_name, .session_id, .prompt_id, .cwd, .tool_input.subagent_type, .last_assistant_message] | map((. // "" | tostring) + "\u0000") | add' <<<"$input" 2>/dev/null)
[ -n "${session_id:-}" ] || exit 0
[ "$event" != "PreToolUse" ] || [ "$agent" = "reviewer" ] || exit 0
messages="${TMPDIR:-/tmp}/claude-replies-${session_id}"
[ "$event" != "Stop" ] || rm -f "$messages"

# Prints the ticket's folder, or nothing when this repo or branch has none, or when more than one matches.
ticket_dir() {
  local project_dir="${CLAUDE_PROJECT_DIR:-$cwd}" main_checkout ticket dir found=""
  ticket=$(git -C "$project_dir" branch --show-current 2>/dev/null | grep -oE '[A-Z][A-Z0-9]+-[0-9]+' | head -n 1)
  [ -n "$ticket" ] || return
  main_checkout=$(git -C "$project_dir" worktree list --porcelain | sed -n '1s/^worktree //p')
  while IFS= read -r dir; do
    case "$dir" in "~/"*) dir="$HOME/${dir#??}" ;; esac
    [ -d "$dir/$ticket" ] || continue
    [ -z "$found" ] || return
    found="$dir/$ticket"
  done < <(jq -r '[.permissions.additionalDirectories[]? | sub("/+$"; "") | select(endswith("/Tickets"))] | unique[]' "$main_checkout/.claude/settings.local.json" 2>/dev/null)
  printf '%s\n' "$found"
}
folder=$(ticket_dir)
[ -n "$folder" ] || exit 0

if [ "$event" = "MessageDisplay" ]; then
  # A message arrives in numbered batches whose hooks overlap, so each is one line, put in order when read.
  (umask 077 && jq -c '{prompt_id, message_id, index, final, delta}' <<<"$input" >>"$messages")
  exit 0
fi

# Prints the newest message of this prompt; fails while batches are missing.
newest_message() {
  jq -Rrn --arg prompt "$prompt_id" '
    [inputs | fromjson? | select(.prompt_id == $prompt)]
    | .[-1].message_id as $newest | map(select(.message_id == $newest)) | sort_by(.index)
    | (map(.delta) | add // ""), (if length == 0 or (.[-1].final and .[-1].index + 1 == length) then empty else error("incomplete") end)' "$1" 2>/dev/null
}

if [ "$event" = "PreToolUse" ]; then
  # The message's last batches are written while this runs; the next message waits for it.
  for _ in 1 2 3 4 5; do
    sleep 0.5
    [ -f "$messages" ] || exit 0
    newest_message "$messages" >/dev/null && break
  done
  claimed="${TMPDIR:-/tmp}/claude-replies-$$-${session_id}"
  mv "$messages" "$claimed" 2>/dev/null || exit 0
  text=$(newest_message "$claimed")
  rm -f "$claimed"
fi
[ -n "$text" ] || exit 0

IFS='|' read -r day heading < <(LC_ALL=C date '+%Y-%m-%d|%b %-d, %Y, %-I:%M %p')
note="$folder/Log $day.md"
separator=""
if [ -s "$note" ]; then
  separator=$'\n'
  [ -z "$(tail -c 1 "$note" 2>/dev/null)" ] || separator=$'\n\n'
fi
if ! printf '%s## %s | Claude\n\n%s\n' "$separator" "$heading" "$text" 2>/dev/null >>"$note"; then
  jq -cn --arg note "$note" '{systemMessage: "Claude'"'"'s reply was not saved to \($note). Use /copy to save it by hand."}'
fi
exit 0
