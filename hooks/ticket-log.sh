#!/usr/bin/env bash
# Appends each of Claude's replies to `Tickets/<ticket id>/Log YYYY-MM-DD.md`. The ticket id comes from the branch name.
# The `Tickets` folder is the entry with that name in `permissions.additionalDirectories` of the main checkout's
# `.claude/settings.local.json`, so subfolders and worktrees share it. Other entries are ignored.
# Without that entry, a ticket id, or exactly one existing ticket folder it writes nothing, and on a ticket branch it says so
# once per session. It only ever appends to that note.
#   Stop            logs the reply that ends the turn, even when stop-check.sh then blocks it, and saves a final plan in
#                   `<ticket id> Spec.md` in the same folder.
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

# Sets `folder` to the ticket's folder. On a ticket branch without exactly one, sets `not_logged` to what is missing instead.
folder=""
not_logged=""
find_ticket_dir() {
  local project_dir="${CLAUDE_PROJECT_DIR:-$cwd}" settings ticket dir searched=""
  ticket=$(git -C "$project_dir" branch --show-current 2>/dev/null | grep -oE '[A-Z][A-Z0-9]+-[0-9]+' | head -n 1)
  [ -n "$ticket" ] || return
  settings="$(git -C "$project_dir" worktree list --porcelain | sed -n '1s/^worktree //p')/.claude/settings.local.json"
  while IFS= read -r dir; do
    case "$dir" in "~/"*) dir="$HOME/${dir#??}" ;; esac
    searched="${searched:+$searched and }$dir"
    [ -d "$dir/$ticket" ] || continue
    if [ -n "$folder" ]; then
      folder=""
      not_logged="Replies for $ticket are not being logged: $searched have a $ticket folder. Keep only this project's in permissions.additionalDirectories in $settings."
      return
    fi
    folder="$dir/$ticket"
  done < <(jq -r '[.permissions.additionalDirectories[]? | sub("/+$"; "") | select(endswith("/Tickets"))] | unique[]' "$settings" 2>/dev/null)
  [ -z "$folder" ] || return
  if [ -n "$searched" ]; then
    not_logged="Replies for $ticket are not being logged: there is no $ticket folder in $searched. Create it, and logging starts with the next reply."
  else
    not_logged="Replies for $ticket are not being logged: this repo has no Tickets folder set. Add its full path to permissions.additionalDirectories in $settings, and logging starts with the next reply."
  fi
}
find_ticket_dir

warn() { [ -z "$1" ] || jq -cn --arg message "$1" '{systemMessage: $message}'; }

# Saves the reply's plan, from `# Plan: <ticket id>` to `Open questions: none`, and prints the reason when it cannot.
# The same two lines find the last saved plan in the note, and only that plan is ever replaced.
save_plan() {
  local no_questions='^[#* ]*open questions[*]*:[* ]*none[.* ]*$'
  local plan ticket spec starts ends start_line end_line before draft
  plan=$(awk -v no_questions="$no_questions" '
    /^# Plan: [A-Z][A-Z0-9]+-[0-9]+/ { plan = ""; found = 1 }
    found { plan = plan $0 "\n" }
    found && tolower($0) ~ no_questions { printf "%s", plan; exit }' <<<"$text")
  if [ -z "$plan" ]; then
    [ -n "$folder" ] && tail -n 1 <<<"${text%$'\n'}" | grep -qiE "$no_questions" || return 0
    printf 'The plan was not saved to the spec note, because it has no "# Plan: %s" line. If it is the plan for that ticket, ask for the full plan again.' "${folder##*/}"
    return
  fi

  ticket=$(head -n 1 <<<"$plan" | grep -oE '[A-Z][A-Z0-9]+-[0-9]+' | head -n 1)
  if [ -z "$folder" ]; then
    printf 'The %s plan was not saved to a spec note: the branch name and the "Tickets" entry in .claude/settings.local.json do not lead to exactly one ticket folder. Fix that, then ask for the full plan again.' "$ticket"
    return
  fi
  if [ "${folder##*/}" != "$ticket" ]; then
    printf 'The %s plan was not saved to a spec note: this branch is for %s.' "$ticket" "${folder##*/}"
    return
  fi

  spec="$folder/$ticket Spec.md"
  [ -e "$spec" ] || : 2>/dev/null >"$spec"
  # Without a saved plan, the lines point just past the end of the note.
  read -r starts ends start_line end_line < <(awk -v heading="^# Plan: $ticket([^0-9A-Za-z-]|\$)" -v no_questions="$no_questions" '
    { sub(/[ \t\r]+$/, "") }
    $0 ~ heading { starts++; start_line = NR }
    starts && tolower($0) ~ no_questions { ends++; end_line = NR }
    END { if (!starts) { start_line = NR + 1; end_line = NR }; print starts + 0, ends + 0, start_line, end_line }' "$spec" 2>/dev/null)
  case "$starts $ends" in
    "0 0" | "1 1" | " ") ;; # Blank when the note cannot be read; the write below then fails and says so.
    *)
      printf 'The plan was not saved to %s: below "# Plan: %s" it needs exactly one "Open questions: none" line, and that heading only once. Fix that or delete the old plan, then ask for the full plan again.' "$spec" "$ticket"
      return
      ;;
  esac
  # Written beside the note and moved over it, so a failed write cannot cut the note short.
  {
    draft=$(mktemp "$folder/.spec.XXXXXX") && cp -p "$spec" "$draft" &&
      before=$(awk -v start_line="$start_line" 'NR < start_line' "$spec") &&
      { [ -z "$before" ] || printf '%s\n\n' "$before"; } >"$draft" &&
      { printf '%s\n' "$plan" && tail -n "+$((end_line + 1))" "$spec"; } >>"$draft" &&
      mv -f "$draft" "$spec" && return
    rm -f "$draft"
  } 2>/dev/null
  printf 'The plan was not saved to %s. Use /copy to save it by hand.' "$spec"
}
warning=""
[ "$event" != "Stop" ] || warning=$(save_plan)
if [ -z "$folder" ]; then
  # The file holds the last reason shown, so each one shows once per session. A plan warning already covers this reply.
  told="${TMPDIR:-/tmp}/claude-not-logged-${session_id}"
  if [ "$event" = "Stop" ] && [ -z "$warning" ] && [ -n "$not_logged" ] && [ "$(cat "$told" 2>/dev/null)" != "$not_logged" ]; then
    printf '%s\n' "$not_logged" >"$told"
    warning="$not_logged"
  fi
  warn "$warning"
  exit 0
fi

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
  warning="Claude's reply was not saved to $note. Use /copy to save it by hand.${warning:+ $warning}"
fi
warn "$warning"
exit 0
