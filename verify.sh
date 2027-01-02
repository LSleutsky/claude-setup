#!/usr/bin/env bash
# Installs this repo into a throwaway HOME and checks the settings merge, what other tools added, and each hook against
# Claude-shaped input. Touches nothing outside that HOME; plugin installs are recorded, not run.
set -u

repo_dir=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d "$HOME/.claude-setup-verify.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch/home"
export TMPDIR="$scratch/tmp"
unset CLAUDE_CONFIG_DIR CLAUDE_PROJECT_DIR
claude_home="$HOME/.claude"
mkdir -p "$claude_home/hooks" "$claude_home/skills" "$claude_home/context" "$HOME/.agents" "$TMPDIR" "$scratch/bin" "$scratch/shared/linked-skill"
failures=0

check() {
  if [ "$2" = "$3" ]; then
    printf 'PASS  %s\n' "$1"
  else
    printf 'FAIL  %s: expected %s, got %s\n' "$1" "$3" "$2"
    failures=$((failures + 1))
  fi
}
has() { grep -qF -- "$2" "$1" && echo yes || echo no; }
count() { wc -l | tr -d ' '; }

printf '#!/bin/sh\necho "$*" >>"%s/plugins.log"\n' "$scratch" >"$scratch/bin/claude"
chmod +x "$scratch/bin/claude"
export PATH="$scratch/bin:$PATH"

# 1. Install over what Omarchy and other tools leave: a shared CLAUDE.md link, a linked skill, and a hook with its own script.
printf 'shared rules\n' >"$HOME/.agents/AGENTS.md"
ln -s "$HOME/.agents/AGENTS.md" "$claude_home/CLAUDE.md"
printf 'linked\n' >"$scratch/shared/linked-skill/SKILL.md"
ln -s "$scratch/shared/linked-skill" "$claude_home/skills/linked-skill"
printf '#!/bin/sh\n' >"$claude_home/hooks/other-tool.sh"
cat >"$claude_home/settings.json" <<EOF
{
  "theme": "kept-theme",
  "permissions": { "additionalDirectories": ["/work/shared"] },
  "hooks": { "SessionStart": [{ "hooks": [{ "type": "command", "command": "bash '$claude_home/hooks/other-tool.sh' session" }] }] }
}
EOF
settings="$claude_home/settings.json"
(cd / && bash "$repo_dir/install.sh") >"$scratch/install1.log" 2>&1
check "install from / exits 0" "$?" "0"
cp "$settings" "$scratch/settings1.json"
(cd "$HOME" && bash "$repo_dir/install.sh") >"$scratch/install2.log" 2>&1
check "reinstall from home exits 0" "$?" "0"
check "reinstall leaves every setting the same" "$(jq -S . "$settings")" "$(jq -S . "$scratch/settings1.json")"
check "settings keep machine-local keys" "$(jq -r '.theme + .permissions.additionalDirectories[0]' "$settings")" "kept-theme/work/shared"
check "settings hold this repo's deny rules" "$(jq -c .permissions.deny "$settings")" "$(jq -c .permissions.deny "$repo_dir/settings.json")"
check "another tool's hook is kept once" "$(grep -c 'other-tool.sh' "$settings")" "1"
check "another tool's hook script is kept" "$([ -f "$claude_home/hooks/other-tool.sh" ] && echo yes)" "yes"
check "this repo's hooks are registered once" "$(jq '[.hooks[][].hooks[].command | select(startswith("~/.claude/hooks/"))] | length' "$settings")" "$(jq '[.hooks[][].hooks[]] | length' "$repo_dir/settings.json")"
check "every hook script exists and runs" "$(jq -r '.hooks[][].hooks[].command | select(startswith("~"))' "$settings" | cut -d' ' -f1 | sed "s#^~#$HOME#" | while read -r c; do [ -x "$c" ] || echo "$c"; done | count)" "0"
check "linked skill is still a link that resolves" "$([ -L "$claude_home/skills/linked-skill" ] && cat "$claude_home/skills/linked-skill/SKILL.md")" "linked"
check "CLAUDE.md is this repo's" "$([ ! -L "$claude_home/CLAUDE.md" ] && cmp -s "$repo_dir/global.md" "$claude_home/CLAUDE.md" && echo yes)" "yes"
check "shared AGENTS.md is untouched" "$(cat "$HOME/.agents/AGENTS.md")" "shared rules"
for owned in rules stacks skills agents hooks; do
  check "$owned installed" "$(for item in "$repo_dir/$owned"/*; do [ "$(basename "$item")" = .DS_Store ] || diff -rq "$item" "$claude_home/$owned/$(basename "$item")"; done | count)" "0"
done
check "plugins requested" "$(grep -c 'plugin install' "$scratch/plugins.log")" "$(($(jq '[.enabledPlugins[] | select(.)] | length' "$repo_dir/settings.json") * 2))"

# 2. Hooks, fed the input Claude Code sends.
repo="$scratch/app"
mkdir -p "$repo/src" "$repo/db/migrations"
git -C "$repo" init -q
printf '{"dependencies":{"next":"16.0.0","react-native":"0.80.0"}}\n' >"$repo/package.json"
hooks="$claude_home/hooks"
export CLAUDE_PROJECT_DIR="$repo"
event() { jq -cn --arg cwd "$repo" --argjson extra "$1" '{session_id:"v",cwd:$cwd} + $extra'; }
bash_guard() { event "$(jq -cn --arg c "$1" '{tool_input:{command:$c}}')" | "$hooks/bash-guard.sh" 2>/dev/null; echo $?; }
bash_guard_decision() {
  local out
  out=$(event "$(jq -cn --arg c "$1" '{tool_input:{command:$c}}')" | "$hooks/bash-guard.sh" 2>/dev/null)
  if [ -z "$out" ]; then echo "allow"; else printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allow"'; fi
}
check "bash-guard: env file" "$(bash_guard 'cat apps/web/.env.local')" "2"
check "bash-guard: example env file" "$(bash_guard 'cat .env.example')" "0"
check "bash-guard: ssh key" "$(bash_guard 'cat ~/.ssh/id_ed25519')" "2"
check "bash-guard: service account json" "$(bash_guard 'cat service-account-prod.json')" "2"
check "bash-guard: wrapped git push" "$(bash_guard 'bash -c "git push"')" "2"
check "bash-guard: wrapped gh pr merge" "$(bash_guard 'bash -c "gh pr merge 1"')" "2"
check "bash-guard: git status" "$(bash_guard 'git status --short')" "0"
check "bash-guard: sudo" "$(bash_guard 'sudo ls')" "2"
check "bash-guard: wrapped sudo" "$(bash_guard 'bash -c "/usr/bin/sudo ls"')" "2"
check "bash-guard: pkexec" "$(bash_guard 'true && pkexec ls')" "2"
check "bash-guard: AUR helper" "$(bash_guard 'paru -Syu')" "2"
check "bash-guard: write to a lockfile" "$(bash_guard 'echo x > package-lock.json')" "2"
check "bash-guard: write to a migration" "$(bash_guard 'echo x > migrations/001.sql')" "2"
check "bash-guard: read migration redirecting elsewhere" "$(bash_guard 'grep foo migrations/001.sql > /tmp/out')" "0"
check "bash-guard: wrapped rm -rf asks" "$(bash_guard_decision 'cd dist && rm -rf tmp')" "ask"
check "bash-guard: bun add asks" "$(bash_guard_decision 'bun add zod')" "ask"
check "bash-guard: uv sync asks" "$(bash_guard_decision 'uv sync')" "ask"
check "bash-guard: poetry add asks" "$(bash_guard_decision 'poetry add httpx')" "ask"
check "bash-guard: git -C reset asks" "$(bash_guard_decision 'git -C . reset --hard')" "ask"

# Prints the exit code, or "ask"/"allow" when the hook exits 0.
file_guard() {
  local tool="$1" path="$2" out rc
  out=$(event "$(jq -cn --arg t "$tool" --arg p "$path" '{tool_name:$t,tool_input:{file_path:$p}}')" | "$hooks/file-guard.sh" 2>/dev/null)
  rc=$?
  if [ "$rc" -ne 0 ]; then echo "$rc"; elif [ -z "$out" ]; then echo "allow"; else printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allow"'; fi
}
check "file-guard: Read .env blocked" "$(file_guard Read "$repo/.env")" "2"
check "file-guard: Read nested .env.local blocked" "$(file_guard Read "$repo/apps/web/.env.local")" "2"
check "file-guard: Read .env.example allowed" "$(file_guard Read "$repo/.env.example")" "allow"
check "file-guard: Read service-account blocked" "$(file_guard Read "$repo/service-account.json")" "2"
check "file-guard: Read ~/.ssh blocked" "$(file_guard Read '~/.ssh/id_ed25519')" "2"
check "file-guard: Read outside repo allowed" "$(file_guard Read /etc/hosts)" "allow"
check "file-guard: Edit ~/.claude/settings.json blocked" "$(file_guard Edit '~/.claude/settings.json')" "2"
check "file-guard: Write env file blocked" "$(file_guard Write "$repo/.env")" "2"
check "file-guard: Write file in repo allowed" "$(file_guard Write "$repo/src/a.ts")" "allow"
check "file-guard: Write migration asks" "$(file_guard Write "$repo/db/migrations/1.sql")" "ask"
check "file-guard: Write outside repo asks" "$(file_guard Write /etc/hosts)" "ask"
check "file-guard: additionalDirectories allowed" "$(file_guard Write /work/shared/a.ts)" "allow"
event '{"directory":"/work/added"}' | "$hooks/add-dir.sh"
check "file-guard: directory added this session allowed" "$(file_guard Write /work/added/a.ts)" "allow"

printf 'app context line\n' >"$claude_home/context/app.md"
check "session-context injects the context file" "$(cd "$repo" && "$hooks/session-context.sh" | grep -c 'app context line')" "1"
check "stack-rules first is React Native" "$("$hooks/stack-rules.sh" first | grep -cF "$(head -n 1 "$repo_dir/stacks/react-native.md")")" "1"
check "stack-rules rest has Next.js and web accessibility" "$("$hooks/stack-rules.sh" rest | grep -cE '^# (Next\.js|Accessibility)')" "2"
# Pure React Native repo must NOT load web DOM accessibility or web-platform stacks.
rn_only="$scratch/rn-only"
mkdir -p "$rn_only"
printf '{"dependencies":{"react-native":"0.82.0"}}\n' >"$rn_only/package.json"
check "stack-rules excludes web DOM rules on pure React Native" "$(CLAUDE_PROJECT_DIR="$rn_only" "$hooks/stack-rules.sh" | grep -cE '^# (Accessibility|Web platform)')" "0"
check "pre-compact gives git state and invariants" "$("$hooks/pre-compact.sh" | grep -cE '^Git state now|^- Invariants:')" "2"

git -C "$repo" add -A
git -C "$repo" -c user.name=v -c user.email=v@v -c commit.gpgsign=false commit -qm init
check "turn-start prints nothing" "$(event '{}' | "$hooks/turn-start.sh" | wc -c | tr -d ' ')" "0"
seq 1 200 | sed 's/^/export const v/; s/$/ = 1/' >"$repo/src/big.ts"
event "$(jq -cn --arg p "$repo/src/big.ts" '{tool_input:{file_path:$p}}')" | "$hooks/post-edit-check.sh" --record-only
event '{"stop_hook_active":false,"last_assistant_message":"done"}' | "$hooks/stop-check.sh" 2>"$scratch/stop.err"
check "stop-check blocks an over-budget turn" "$?" "2"
check "stop-check names the budget" "$(has "$scratch/stop.err" 'The budget is 150 added lines')" "yes"
event '{"stop_hook_active":true,"last_assistant_message":"done"}' | "$hooks/stop-check.sh" 2>/dev/null
check "stop-check lets the justified turn end" "$?" "0"

# Test files do not trip the non-test bloat budget.
event '{}' | "$hooks/turn-start.sh"
seq 1 200 | sed 's/^/export const t/; s/$/ = 1/' >"$repo/src/big.test.ts"
event '{"stop_hook_active":false}' | "$hooks/stop-check.sh" 2>/dev/null
check "stop-check excludes test files from bloat budget" "$?" "0"
rm -f "$repo/src/big.test.ts"

# Net-negative refactors do not trip line_budget.
seq 1 220 | sed 's/^/export const old/; s/$/ = 1/' >"$repo/src/shrink.ts"
git -C "$repo" add src/shrink.ts
git -C "$repo" -c user.name=v -c user.email=v@v -c commit.gpgsign=false commit -qm shrink-base
event '{}' | "$hooks/turn-start.sh"
seq 1 160 | sed 's/^/export const clean/; s/$/ = 1/' >"$repo/src/shrink.ts"
event '{"stop_hook_active":false}' | "$hooks/stop-check.sh" 2>/dev/null
check "stop-check allows net-negative refactor over 150 added lines" "$?" "0"
git -C "$repo" checkout -- src/shrink.ts

# Multi-turn slop isolation + POSIX octal em-dash + tightened narrating comment checks.
printf 'export const keep = 1;\n' >"$repo/src/tracked.ts"
git -C "$repo" add src/tracked.ts
git -C "$repo" -c user.name=v -c user.email=v@v -c commit.gpgsign=false commit -qm tracked
event '{}' | "$hooks/turn-start.sh"
printf 'export const x = input as unknown as User;\n' >>"$repo/src/tracked.ts"
event '{"stop_hook_active":false}' | "$hooks/stop-check.sh" 2>/dev/null
check "turn 1 catches cast in tracked file" "$?" "2"
event '{"stop_hook_active":true}' | "$hooks/stop-check.sh" 2>/dev/null
check "turn 1 ends cleanly" "$?" "0"
git -C "$repo" config diff.mnemonicPrefix true
git -C "$repo" config diff.noprefix true
event '{}' | "$hooks/turn-start.sh"
printf '// Fixed header height\nexport const label = "\303\227";\n' >>"$repo/src/tracked.ts"
event '{"stop_hook_active":false}' | "$hooks/stop-check.sh" 2>/dev/null
check "turn 2 ignores prior cast and valid UI copy/comment" "$?" "0"
git -C "$repo" config --unset diff.mnemonicPrefix
git -C "$repo" config --unset diff.noprefix
event '{}' | "$hooks/turn-start.sh"
sed '$d' "$repo/src/tracked.ts" >"$scratch/previous"
cat "$scratch/previous" >"$repo/src/tracked.ts"
printf '// AI dash \342\200\224 slop\n' >>"$repo/src/tracked.ts"
event '{"stop_hook_active":false}' | "$hooks/stop-check.sh" 2>/dev/null
check "stop-check catches a same-line-count shell edit in a dirty file" "$?" "2"
event '{"stop_hook_active":true}' | "$hooks/stop-check.sh" 2>/dev/null

# Project-reference tsconfig ("files": []) invokes tsc -p <ref> --noEmit, never tsc -b --noEmit.
mkdir -p "$repo/node_modules/.bin"
cat >"$repo/node_modules/.bin/tsc" <<'EOF'
#!/bin/sh
touch "$0.ran"
for arg in "$@"; do
  if [ "$arg" = "-b" ]; then
    echo "error TS5094: Compiler option '--noEmit' may not be used with '--build'."
    exit 1
  fi
done
exit 0
EOF
chmod +x "$repo/node_modules/.bin/tsc"
printf 'node_modules\n' >"$repo/.gitignore"
printf '{"files":[],"references":[{"path":"./tsconfig.app.json"}]}\n' >"$repo/tsconfig.json"
printf '{}\n' >"$repo/tsconfig.app.json"
event '{}' | "$hooks/turn-start.sh"
printf 'export const ok = 1;\n' >"$repo/src/ref.ts"
event '{"stop_hook_active":false}' | "$hooks/stop-check.sh" 2>/dev/null
check "stop-check checks tsconfig references without tsc -b --noEmit" "$?" "0"

rm -f "$repo/node_modules/.bin/tsc.ran"
event '{}' | "$hooks/turn-start.sh"
printf 'export const ok = 2;\n' >"$repo/src/ref.ts"
event '{}' | "$hooks/stop-check.sh" 2>/dev/null
check "same-line-count shell edit in an untracked file runs tsc" "$(test -f "$repo/node_modules/.bin/tsc.ran" && echo yes)" "yes"

# Monorepo stack-rules discovery from a subdirectory (sibling package.json + nested Cargo.toml).
mono="$scratch/mono"
mkdir -p "$mono/apps/web" "$mono/packages/api" "$mono/services"
git -C "$mono" init -q
printf '{"dependencies":{"next":"16.0.0"}}\n' >"$mono/apps/web/package.json"
printf '{"dependencies":{"@nestjs/core":"11.0.0"}}\n' >"$mono/packages/api/package.json"
git -C "$mono" add -A
check "stack-rules finds sibling package from subdir" "$(CLAUDE_PROJECT_DIR="$mono/apps/web" "$hooks/stack-rules.sh" | grep -c '^# NestJS')" "1"
if cargo --version >/dev/null 2>&1; then
  cargo new -q --vcs none "$mono/services/worker" && printf 'axum = "0.8"\n' >>"$mono/services/worker/Cargo.toml"
  git -C "$mono" add services/worker/Cargo.toml
  check "stack-rules picks nested Cargo.toml in polyglot repo" "$(CLAUDE_PROJECT_DIR="$mono/apps/web" "$hooks/stack-rules.sh" | grep -c '^# Axum')" "1"
fi

# Ticket log: replies land in the branch's ticket note, only where the repo names a tickets folder.
git -C "$repo" checkout -q -b feature/ABC-123-login
tickets="$scratch/My Vault/Tickets"
mkdir -p "$tickets/ABC-123" "$repo/.claude"
ticket_log() { event "$1" | "$hooks/ticket-log.sh"; }
logged() { cat "$tickets/ABC-123"/Log\ *.md 2>/dev/null; }
not_logged() { ticket_log '{"hook_event_name":"Stop","last_assistant_message":"unsaved"}' | jq -r .systemMessage; }
check "ticket-log: a branch without a ticket says nothing" "$(CLAUDE_PROJECT_DIR="$mono" not_logged)" ""
check "ticket-log: only the end of a turn says it is not logging" "$(ticket_log '{"hook_event_name":"MessageDisplay","prompt_id":"p1","message_id":"m0","index":0,"final":true,"delta":"x"}')" ""
check "ticket-log: a repo without the setting says so" "$(not_logged | grep -cF "ABC-123 are not being logged: this repo has no Tickets folder set")" "1"
check "ticket-log: it says so once per session" "$(not_logged)" ""
check "ticket-log: a new session says so again" "$(ticket_log '{"session_id":"v2","hook_event_name":"Stop","last_assistant_message":"unsaved"}' | grep -c 'not being logged')" "1"
check "ticket-log: no setting writes nothing" "$(logged)" ""
mkdir -p "$scratch/sibling/ABC-123" "$scratch/other/Tickets/BOTH-1" "$tickets/BOTH-1"
jq -n --arg dir "$tickets" --arg sibling "$scratch/sibling" --arg other "$scratch/other/Tickets" '{permissions:{additionalDirectories:[$sibling, $dir, $other]}}' >"$repo/.claude/settings.local.json"
ticket_log '{"hook_event_name":"MessageDisplay","prompt_id":"p1","message_id":"m1","index":1,"final":true,"delta":"tests pass"}'
ticket_log '{"hook_event_name":"MessageDisplay","prompt_id":"p1","message_id":"m1","index":0,"final":false,"delta":"summary\n"}'
ticket_log '{"hook_event_name":"PreToolUse","prompt_id":"p1","tool_name":"Agent","tool_input":{"subagent_type":"reviewer"}}'
ticket_log '{"hook_event_name":"PreToolUse","prompt_id":"p1","tool_name":"Agent","tool_input":{"subagent_type":"reviewer"}}'
check "ticket-log: saves the text before the reviewer once" "$(logged | tail -n +3)" "summary"$'\n'"tests pass"
printf 'my own note' >>"$(ls "$tickets/ABC-123"/Log\ *.md)"
check "ticket-log: a saved reply prints nothing" "$(ticket_log '{"hook_event_name":"Stop","prompt_id":"p1","last_assistant_message":"findings"}')" ""
check "ticket-log: appends below what was typed" "$(logged | grep -v '^$' | sed 's/^## .* | Claude$/HEADING/' | tr '\n' ',')" "HEADING,summary,tests pass,my own note,HEADING,findings,"
check "ticket-log: heading has date and time" "$(logged | grep -cE '^## [A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}, [0-9]{1,2}:[0-9]{2} [AP]M \| Claude$')" "2"
git -C "$repo" worktree add -q "$scratch/worktree" -b XYZ-9
mkdir "$tickets/XYZ-9"
CLAUDE_PROJECT_DIR="$scratch/worktree" ticket_log '{"hook_event_name":"Stop","last_assistant_message":"from worktree"}'
check "ticket-log: a worktree uses the main checkout's setting" "$(cat "$tickets/XYZ-9"/Log\ *.md | grep -c 'from worktree')" "1"
rm "$tickets/XYZ-9"/Log\ *.md
mkdir "$tickets/XYZ-9/Log $(date +%Y-%m-%d).md"
check "ticket-log: a failed write warns" "$(CLAUDE_PROJECT_DIR="$scratch/worktree" ticket_log '{"hook_event_name":"Stop","last_assistant_message":"lost"}' | jq -r '.systemMessage | startswith("Claude'"'"'s reply was not saved")')" "true"
rm -r "$tickets/XYZ-9"
check "ticket-log: a missing ticket folder says which one" "$(CLAUDE_PROJECT_DIR="$scratch/worktree" not_logged | grep -cF "there is no XYZ-9 folder in ")" "1"
mkdir "$tickets/XYZ-9"
check "ticket-log: logging starts once the folder exists" "$(CLAUDE_PROJECT_DIR="$scratch/worktree" not_logged)$(cat "$tickets/XYZ-9"/Log\ *.md | grep -c unsaved)" "1"
rm -r "$tickets/XYZ-9"
git -C "$scratch/worktree" checkout -q -b BOTH-1
check "ticket-log: a ticket in two Tickets folders says so" "$(CLAUDE_PROJECT_DIR="$scratch/worktree" not_logged | grep -cF "have a BOTH-1 folder")" "1"
check "ticket-log: a ticket in two Tickets folders writes nothing" "$(ls "$tickets/BOTH-1" "$scratch/other/Tickets/BOTH-1" | grep -c Log)" "0"
check "ticket-log: other additionalDirectories are ignored" "$(ls "$scratch/sibling/ABC-123")" ""
rmdir "$tickets/BOTH-1"
check "ticket-log: never creates a ticket folder" "$(ls "$tickets")" "ABC-123"

# Final plans: saved in the ticket's spec note, never in another project's note for the same ticket id.
spec="$tickets/ABC-123/ABC-123 Spec.md"
reply() { ticket_log "$(jq -cn --arg text "$1" '{hook_event_name:"Stop",last_assistant_message:$text}')"; }
plan() { printf '# Plan: %s\n\n%s\n\n%s' "$1" "$2" "${3:-Open questions: none}"; }
properties=$'---\nticket: mine\n---'
printf '%s\n# Old plan\n\nno plan heading\n\n---\n\n# Revised plan\n\nOpen questions: none\n' "$properties" >"$spec"
cp "$spec" "$scratch/spec.before"
reply "$(plan ABC-123 "Phase 1: draft" $'Open questions:\n1. Which one? Default: the first.')"
check "spec: a plan with open questions is not saved" "$(cmp "$spec" "$scratch/spec.before" && echo same)" "same"
check "spec: a saved plan prints nothing" "$(reply "$(plan ABC-123 'Phase 1: first \n & %s')")" ""
check "spec: the plan replaces an old one without a heading and keeps the properties" "$(cat "$spec")" "$properties"$'\n# Plan: ABC-123\n\nPhase 1: first \\n & %s\n\nOpen questions: none'
reply "Intro"$'\n\n'"$(plan ABC-123 "Phase 1: second" '**Open questions:** none')"$'\n\n'"Outro"
check "spec: a changed plan replaces the old one" "$(cat "$spec")" "$properties"$'\n# Plan: ABC-123\n\nPhase 1: second\n\n**Open questions:** none'
cp "$spec" "$scratch/spec.once"
reply "$(plan ABC-123 "Phase 1: second" '**Open questions:** none')"
check "spec: saving the same plan again changes nothing" "$(cmp "$spec" "$scratch/spec.once" && echo same)" "same"
cp "$spec" "$scratch/spec.before"
reply "just a reply"
check "spec: a plan for another ticket warns" "$(reply "$(plan XYZ-9 other)" | jq -r .systemMessage)" "The XYZ-9 plan was not saved to a spec note: this branch is for ABC-123."
check "spec: a plan without its heading warns" "$(reply "Open questions: none" | grep -c 'was not saved')" "1"
check "spec: none of those touched the note" "$(cmp "$spec" "$scratch/spec.before" && echo same)" "same"

project2="$scratch/project2"
tickets2="$scratch/Second Vault/Tickets"
spec2="$tickets2/ABC-123/ABC-123 Spec.md"
mkdir -p "$project2/.claude" "$tickets2/ABC-123"
git -C "$project2" init -q
git -C "$project2" checkout -q -b feature/ABC-123-login-v2
check "spec: a repo without the entry warns" "$(CLAUDE_PROJECT_DIR="$project2" reply "$(plan ABC-123 lost)" | grep -c 'was not saved')" "1"
jq -n --arg dir "$tickets2" '{permissions:{additionalDirectories:[$dir]}}' >"$project2/.claude/settings.local.json"
CLAUDE_PROJECT_DIR="$project2" reply "$(plan ABC-123 "project two")"
check "spec: the second project's plan is in its own note, created when missing" "$(grep -c 'project two' "$spec2")" "1"
check "spec: the first project's note is byte-for-byte the same" "$(cmp "$spec" "$scratch/spec.before" && echo same)" "same"
cp "$spec2" "$scratch/spec2.before"
(cd "$project2" && reply "$(plan ABC-123 "project one")")
check "spec: the launch repo decides, not the current directory" "$(grep -c 'project one' "$spec")$(cmp "$spec2" "$scratch/spec2.before" && echo same)" "1same"

cp "$spec" "$scratch/spec.before"
chmod 400 "$spec"
check "spec: a failed write warns and keeps the note" "$(reply "$(plan ABC-123 lost)" | grep -c 'was not saved')$(cmp "$spec" "$scratch/spec.before" && echo same)" "1same"
chmod 600 "$spec"
printf '%s\n\n%s\n' "$(plan ABC-123 "copy one")" "$(plan ABC-123 "copy two")" >"$spec"
reply "$(plan ABC-123 "only one")"
check "spec: two old copies become one plan, without properties" "$(cat "$spec")" "$(plan ABC-123 "only one")"
printf -- '---\nnever closed\n' >"$spec"
reply "$(plan ABC-123 "only one")"
check "spec: an unclosed properties block is not kept" "$(cat "$spec")" "$(plan ABC-123 "only one")"
check "spec: no temp file is left behind" "$(ls -A "$tickets/ABC-123" "$tickets2/ABC-123" | grep -c '^\.spec')" "0"

printf '{"model":{"display_name":"Model"},"workspace":{"current_dir":"%s"}}' "$repo" | "$hooks/statusline.sh" >"$scratch/status.out" 2>"$scratch/status.err"
check "statusline renders" "$(has "$scratch/status.out" Model)$(wc -c <"$scratch/status.err" | tr -d ' ')" "yes0"
event '{}' | "$hooks/session-end.sh"
check "session-end clears temp files" "$(ls "$TMPDIR" | grep -c 'claude-.*-v$')" "0"

# 3. The guards also run where there is no repo.
for dir in "$HOME" / /tmp; do
  check "hooks run in $dir" "$(cd "$dir" && export CLAUDE_PROJECT_DIR="$dir" && for run in "session-context.sh" "stack-rules.sh first" "turn-start.sh" "pre-compact.sh" "stop-check.sh"; do jq -cn --arg cwd "$dir" '{session_id:"w",cwd:$cwd}' | "$hooks/"$run >/dev/null 2>"$scratch/dir.err" || echo "$run failed"; cat "$scratch/dir.err"; done)" ""
done

printf '\n%s failed\n' "$failures"
[ "$failures" -eq 0 ]
