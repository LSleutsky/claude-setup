#!/usr/bin/env bash
# Builds ~/.claude from this repo. Run after cloning, and again after any change here.
#
# Owned by this repo, replaced every run:
#   1. ~/.claude/CLAUDE.md  rules/  stacks/  and every hooks/ script in this repo
#   2. ~/.claude/skills/<name> and ~/.claude/agents/<name>.md for every name in this repo
#   3. Every key of ~/.claude/settings.json that this repo's settings.json sets; "permissions.allow", "permissions.ask", "permissions.deny" and "statusLine" are replaced whole, and so are this repo's entries in "hooks"
#   4. Every plugin "enabledPlugins" turns on, installed at user scope
#
# Machine-local, never touched:
#   1. ~/.claude/context/, worklogs/ and docs/ (written by /map, /note, /log, /design-doc)
#   2. ~/.claude/skills/synced and any other skill or agent not from this repo
#   3. Hooks that other tools added, in settings.json and in ~/.claude/hooks/
#   4. ~/.claude/projects/ (transcripts, auto memory), credentials, and every other key in settings.json, including permissions.additionalDirectories

set -eu

repo_dir=$(cd "$(dirname "$0")" && pwd)
target="$HOME/.claude"
backups="$HOME/.claude-setup-backups"
manifest="$target/.claude-setup-manifest"
installed_settings="$target/.claude-setup-settings.json"

command -v jq >/dev/null 2>&1 || { echo "jq is required. Install it and rerun." >&2; exit 1; }
command -v git >/dev/null 2>&1 || { echo "git is required. Install it and rerun." >&2; exit 1; }
[ -f "$repo_dir/global.md" ] || { echo "run this from the setup repo" >&2; exit 1; }

mkdir -p "$target/rules" "$target/stacks" "$target/hooks" "$target/skills" "$target/agents" "$target/context" "$target/worklogs" "$target/docs" "$target/plans" "$backups"

# settings.json is merged before anything is replaced, so a file jq cannot merge stops the run with ~/.claude untouched.
# Every key the last run installed is removed first, so a key deleted from this repo is deleted here too.
# jq's * is a recursive object merge, so machine-local keys such as permissions.additionalDirectories survive.
existing="{}"
other_hooks="{}"
if [ -s "$target/settings.json" ]; then
  previous=$(jq -c . "$installed_settings" 2>/dev/null) || previous="{}"
  existing=$(jq --argjson previous "$previous" '
    reduce ($previous | paths(type != "object") | select(all(.[]; type == "string"))) as $path (.; . as $settings | try delpaths([$path]) catch $settings)
    | del(.permissions.allow, .permissions.ask, .permissions.deny, .hooks, .statusLine)' "$target/settings.json") ||
    { echo "$target/settings.json could not be merged. Fix or remove it and rerun; nothing was changed." >&2; exit 1; }
  other_hooks=$(jq '.hooks // {} | map_values(map(.hooks |= map(select((.command // "") | startswith("~/.claude/hooks/") | not))) | map(select(.hooks | length > 0)))' "$target/settings.json") ||
    { echo "the hooks in $target/settings.json could not be merged. Fix them and rerun; nothing was changed." >&2; exit 1; }
fi
merged=$(jq -n --argjson existing "$existing" --argjson other_hooks "$other_hooks" --slurpfile repo "$repo_dir/settings.json" '
  reduce ($other_hooks | to_entries[]) as $event ($existing * $repo[0]; .hooks[$event.key] += $event.value)') ||
  { echo "$repo_dir/settings.json could not be merged; nothing was changed." >&2; exit 1; }

# Omarchy links CLAUDE.md to the file every agent shares; cp would write through a link and overwrite its target.
[ ! -L "$target/CLAUDE.md" ] || rm -f "$target/CLAUDE.md"

backup=$(mktemp -d "$backups/$(date +%Y%m%d-%H%M%S).XXXXXX")
for owned in CLAUDE.md settings.json rules stacks hooks skills agents; do
  [ ! -e "$target/$owned" ] || cp -RP "$target/$owned" "$backup/"
done
find "$backups" -mindepth 1 -maxdepth 1 -type d | sort -r | tail -n +6 | while IFS= read -r old_backup; do
  rm -rf "$old_backup"
done

# Remove what the last run installed, so a skill or agent deleted from this repo is deleted here too.
if [ -f "$manifest" ]; then
  while IFS= read -r owned; do
    case "$owned" in
      *..* | skills/synced | skills/*/*) ;;
      skills/?* | agents/?*.md | hooks/?*.sh) rm -rf "${target:?}/$owned" ;;
    esac
  done <"$manifest"
fi

rm -rf "$target/rules" "$target/stacks"
mkdir -p "$target/rules" "$target/stacks" "$target/hooks"
cp "$repo_dir/global.md" "$target/CLAUDE.md"
cp "$repo_dir"/rules/*.md "$target/rules/"
cp "$repo_dir"/stacks/*.md "$target/stacks/"
cp "$repo_dir"/hooks/*.sh "$target/hooks/"
chmod +x "$target"/hooks/*.sh

: >"$manifest.tmp"
for hook_file in "$repo_dir"/hooks/*.sh; do
  echo "hooks/$(basename "$hook_file")" >>"$manifest.tmp"
done
for skill_dir in "$repo_dir"/skills/*/; do
  skill_dir="${skill_dir%/}"
  skill_name=$(basename "$skill_dir")
  rm -rf "${target:?}/skills/$skill_name"
  cp -RP "$skill_dir" "$target/skills/$skill_name"
  echo "skills/$skill_name" >>"$manifest.tmp"
done
for agent_file in "$repo_dir"/agents/*.md; do
  agent_name=$(basename "$agent_file")
  cp "$agent_file" "$target/agents/$agent_name"
  echo "agents/$agent_name" >>"$manifest.tmp"
done
mv "$manifest.tmp" "$manifest"
find "$target/skills" "$target/agents" -name .DS_Store -delete

printf '%s\n' "$merged" >"$target/settings.json.tmp"
chmod 600 "$target/settings.json.tmp"
mv "$target/settings.json.tmp" "$target/settings.json"
cp "$repo_dir/settings.json" "$installed_settings"

# `enabledPlugins` only enables, so every plugin it turns on is installed here; both commands succeed when already done.
if command -v claude >/dev/null 2>&1; then
  claude plugin marketplace add anthropics/claude-plugins-official || echo "note: could not sync plugin marketplace (offline?); rerun install.sh when online" >&2
  jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$repo_dir/settings.json" | while IFS= read -r plugin; do
    claude plugin install "$plugin" || echo "note: could not install plugin $plugin; rerun install.sh when online" >&2
  done
else
  echo "note: claude is not on PATH, so plugins were not installed. Install Claude Code and rerun." >&2
fi

echo "installed into $target (backup: $backup)"
echo "verify in a repo: /context  /hooks  /permissions"
