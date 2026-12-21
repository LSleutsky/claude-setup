#!/usr/bin/env bash
# Prints the framework rules under ~/.claude/stacks that this repo's package.json and Cargo.toml dependencies call for.
# Path-scoped rules cannot tell a React Native screen from a web component; the dependency list can.
# A SessionStart hook's output is capped at 10,000 characters, so it is registered twice: `first` prints the first selected
# stack (React Native, the largest, when the repo has it) and `rest` the others. With no argument, every selected stack prints.

set -u

project_dir="${CLAUDE_PROJECT_DIR:-$PWD}"
stacks="$HOME/.claude/stacks"
cd "$project_dir" || exit 0

# Root, the launch directory, and every tracked workspace package, so monorepos are covered.
manifests=()
repo_root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
[ -f "$repo_root/package.json" ] && manifests+=("$repo_root/package.json")
[ -f package.json ] && manifests+=("$PWD/package.json")
while IFS= read -r manifest; do
  [ -n "$manifest" ] && manifests+=("$PWD/$manifest")
done < <(git ls-files -- '*/package.json' 2>/dev/null)

dependencies=""
[ "${#manifests[@]}" -gt 0 ] && dependencies=$(jq -r '(.dependencies // {}) + (.devDependencies // {}) + (.peerDependencies // {}) | keys[]' "${manifests[@]}" 2>/dev/null | sort -u)
# Cargo lists every workspace member's dependencies; --no-deps and --offline keep it fast and off the network.
dependencies="${dependencies}"$'\n'"$(cargo metadata --no-deps --offline --format-version 1 2>/dev/null | jq -r '.packages[].dependencies[].name' 2>/dev/null)"
has() { printf '%s\n' "$dependencies" | grep -qxF -- "$1"; }

selected=()
has react-native && selected+=(react-native)
has next && selected+=(nextjs)
{ has react-router || has @react-router/dev; } && selected+=(react-router)
has @nestjs/core && selected+=(nestjs)
{ has @tanstack/react-router || has @tanstack/react-start; } && selected+=(tanstack-router)
has @tanstack/react-query && selected+=(tanstack-query)
has tailwindcss && selected+=(tailwind)
has tokio && selected+=(tokio)
has axum && selected+=(axum)
has sqlx && selected+=(sqlx)
has clap && selected+=(clap)
[ "${#selected[@]}" -gt 0 ] || exit 0
case "${1:-}" in
  first) selected=("${selected[0]}") ;;
  rest) selected=("${selected[@]:1}") ;;
esac
[ "${#selected[@]}" -gt 0 ] || exit 0

printf 'Framework rules for this repo, chosen from its dependencies. Like a rule file, they constrain the code you write and are never a reason to change untouched code:\n\n'
for stack in "${selected[@]}"; do
  cat "$stacks/$stack.md"
  printf '\n'
done
