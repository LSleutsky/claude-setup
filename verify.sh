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
mkdir -p "$repo/src"
git -C "$repo" init -q
printf '{"dependencies":{"next":"16.0.0","react-native":"0.80.0"}}\n' >"$repo/package.json"
hooks="$claude_home/hooks"
export CLAUDE_PROJECT_DIR="$repo"
event() { jq -cn --arg cwd "$repo" --argjson extra "$1" '{session_id:"v",cwd:$cwd} + $extra'; }
bash_guard() { event "$(jq -cn --arg c "$1" '{tool_input:{command:$c}}')" | "$hooks/bash-guard.sh" 2>/dev/null; echo $?; }
check "bash-guard: env file" "$(bash_guard 'cat apps/web/.env.local')" "2"
check "bash-guard: example env file" "$(bash_guard 'cat .env.example')" "0"
check "bash-guard: ssh key" "$(bash_guard 'cat ~/.ssh/id_ed25519')" "2"
check "bash-guard: wrapped git push" "$(bash_guard 'bash -c "git push"')" "2"
check "bash-guard: git status" "$(bash_guard 'git status --short')" "0"
check "bash-guard: sudo" "$(bash_guard 'sudo ls')" "2"
check "bash-guard: wrapped sudo" "$(bash_guard 'bash -c "/usr/bin/sudo ls"')" "2"
check "bash-guard: pkexec" "$(bash_guard 'true && pkexec ls')" "2"
check "bash-guard: alias that hides sudo" "$(bash_guard 'pacupdate')" "2"
check "bash-guard: pacman query" "$(bash_guard 'pacman -Qo /etc/passwd')" "0"
check "bash-guard: write to a lockfile" "$(bash_guard 'echo x > package-lock.json')" "2"

# Prints the exit code, then "ask" when the hook asks the user.
write_guard() { event "$(jq -cn --arg p "$1" '{tool_input:{file_path:$p}}')" | "$hooks/write-guard.sh" 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision; echo "${PIPESTATUS[1]}"; }
check "write-guard: env file" "$(write_guard "$repo/.env")" "2"
check "write-guard: file in the repo" "$(write_guard "$repo/src/a.ts")" "0"
check "write-guard: migration asks" "$(write_guard "$repo/db/migrations/1.sql" | head -n 1)" "ask"
check "write-guard: outside the repo asks" "$(write_guard /etc/hosts | head -n 1)" "ask"
check "write-guard: additionalDirectories" "$(write_guard /work/shared/a.ts)" "0"
event '{"directory":"/work/added"}' | "$hooks/add-dir.sh"
check "write-guard: directory added this session" "$(write_guard /work/added/a.ts)" "0"

printf 'app context line\n' >"$claude_home/context/app.md"
check "session-context injects the context file" "$(cd "$repo" && "$hooks/session-context.sh" | grep -c 'app context line')" "1"
check "stack-rules first is React Native" "$("$hooks/stack-rules.sh" first | grep -cF "$(head -n 1 "$repo_dir/stacks/react-native.md")")" "1"
check "stack-rules rest is Next.js" "$("$hooks/stack-rules.sh" rest | grep -cF "$(head -n 1 "$repo_dir/stacks/nextjs.md")")" "1"
check "pre-compact gives git state" "$("$hooks/pre-compact.sh" | grep -c '^Git state now')" "1"

git -C "$repo" add -A
git -C "$repo" -c user.name=v -c user.email=v@v -c commit.gpgsign=false commit -qm init
check "turn-start prints nothing" "$(event '{}' | "$hooks/turn-start.sh" | wc -c | tr -d ' ')" "0"
seq 1 200 | sed 's/^/export const v/; s/$/ = 1/' >"$repo/src/big.ts"
event "$(jq -cn --arg p "$repo/src/big.ts" '{tool_input:{file_path:$p}}')" | "$hooks/post-edit-check.sh" --record-only
event '{"stop_hook_active":false,"last_assistant_message":"done"}' | "$hooks/stop-check.sh" 2>"$scratch/stop.err"
check "stop-check blocks an over-budget turn" "$?" "2"
check "stop-check names the budget" "$(has "$scratch/stop.err" 'The budget is 150 added lines')" "yes"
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
