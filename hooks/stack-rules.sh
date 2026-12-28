#!/usr/bin/env bash
# Prints the framework rules under ~/.claude/stacks that this repo's package.json and Cargo.toml dependencies call for.
# Path-scoped rules cannot tell a React Native screen from a web component; the dependency list can.
# A SessionStart hook's output is capped at 10,000 characters, so it is registered twice: `first` prints the first selected
# stack (React Native, the largest, when the repo has it) and `rest` the others. With no argument, every selected stack prints.

set -u

project_dir="${CLAUDE_PROJECT_DIR:-$PWD}"
stacks="$HOME/.claude/stacks"
cd "$project_dir" || exit 0

# Root, the launch directory, and every tracked workspace package, so monorepos and polyglot repos are covered from any subdir.
manifests=()
repo_root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
[ -f "$repo_root/package.json" ] && manifests+=("$repo_root/package.json")
[ "$PWD" != "$repo_root" ] && [ -f "$PWD/package.json" ] && manifests+=("$PWD/package.json")
while IFS= read -r manifest; do
  [ -n "$manifest" ] && [ -f "$repo_root/$manifest" ] && manifests+=("$repo_root/$manifest")
done < <(git -C "$repo_root" ls-files -- '*/package.json' 2>/dev/null)

dependencies=""
[ "${#manifests[@]}" -gt 0 ] && dependencies=$(jq -r '(.dependencies // {}) + (.devDependencies // {}) + (.peerDependencies // {}) | keys[]' "${manifests[@]}" 2>/dev/null | sort -u)

# Cargo lists every workspace member's dependencies; discover workspaces anywhere in the repo, offline and fast.
if command -v cargo >/dev/null 2>&1; then
  cargo_manifests=()
  while IFS= read -r manifest; do
    [ -n "$manifest" ] && [ -f "$repo_root/$manifest" ] && cargo_manifests+=("$repo_root/$manifest")
  done < <(git -C "$repo_root" ls-files -- 'Cargo.toml' '*/Cargo.toml' 2>/dev/null)
  [ "${#cargo_manifests[@]}" -eq 0 ] && [ -f "$PWD/Cargo.toml" ] && cargo_manifests+=("$PWD/Cargo.toml")
  if [ "${#cargo_manifests[@]}" -gt 0 ]; then
    cargo_deps=$(for manifest in "${cargo_manifests[@]}"; do
      cargo locate-project --workspace --manifest-path "$manifest" --message-format plain 2>/dev/null
    done | sort -u | while IFS= read -r ws; do
      [ -n "$ws" ] && cargo metadata --no-deps --offline --format-version 1 --manifest-path "$ws" 2>/dev/null | jq -r '.packages[].dependencies[].name' 2>/dev/null
    done)
    [ -n "$cargo_deps" ] && dependencies="${dependencies}"$'\n'"${cargo_deps}"
  fi
fi
has() { printf '%s\n' "$dependencies" | grep -qxF -- "$1"; }

selected=()
has react-native && selected+=(react-native)
has next && selected+=(nextjs)
{ has react-router || has @react-router/dev; } && selected+=(react-router)
has @nestjs/core && selected+=(nestjs)
{ has @tanstack/react-router || has @tanstack/react-start; } && selected+=(tanstack-router)
has @tanstack/react-query && selected+=(tanstack-query)
has tailwindcss && selected+=(tailwind)
if has react-dom || has next || has react-router || has @react-router/dev || has @tanstack/react-router || has @tanstack/react-start || has vite || has astro || has vue || has svelte || has @sveltejs/kit || has solid-js || has preact; then
  selected+=(accessibility web-platform)
fi
has tokio && selected+=(tokio)
has axum && selected+=(axum)
has sqlx && selected+=(sqlx)
has clap && selected+=(clap)
[ "${#selected[@]}" -gt 0 ] || exit 0

# Keep each SessionStart hook output under Claude Code's 10,000-character cap: `first` packs up to ~8,500 bytes
# (keeping `react-native` isolated when it is first), and `rest` emits the remainder.
if [ "${1:-}" = "first" ] || [ "${1:-}" = "rest" ]; then
  first_batch=()
  rest_batch=()
  first_bytes=0
  for stack in "${selected[@]}"; do
    [ -f "$stacks/$stack.md" ] || continue
    size=$(wc -c <"$stacks/$stack.md" | tr -d ' ')
    if [ "${#first_batch[@]}" -eq 0 ]; then
      first_batch+=("$stack")
      first_bytes=$((first_bytes + size))
    elif [ "${first_batch[0]}" != "react-native" ] && [ "${#rest_batch[@]}" -eq 0 ] && [ $((first_bytes + size)) -le 8500 ]; then
      first_batch+=("$stack")
      first_bytes=$((first_bytes + size))
    else
      rest_batch+=("$stack")
    fi
  done
  if [ "$1" = "first" ]; then
    selected=("${first_batch[@]}")
  else
    selected=(${rest_batch[@]+"${rest_batch[@]}"})
  fi
fi
[ "${#selected[@]}" -gt 0 ] || exit 0

printf 'Framework rules for this repo, chosen from its dependencies. Like a rule file, they constrain the code you write and are never a reason to change untouched code:\n\n'
for stack in "${selected[@]}"; do
  [ -f "$stacks/$stack.md" ] || continue
  cat "$stacks/$stack.md"
  printf '\n'
done
