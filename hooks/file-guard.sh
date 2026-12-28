#!/usr/bin/env bash
# PreToolUse hook (Read|Edit|Write|NotebookEdit). Three outcomes:
#
#   1. Blocked (exit 2, stderr to Claude): reading or writing env or credential files, and writing lockfiles,
#      anything under .git/, or Claude Code settings files. These change only by the user's hand or their own tool.
#   2. Asked (JSON permissionDecision "ask", reason shown in the prompt): writing a migration, a file under the
#      installed setup in ~/.claude, or a path outside the working directories. The user approves once in the prompt;
#      /add-dir <path> stops the prompts for a directory for the rest of the session, permissions.additionalDirectories for good.
#   3. Allowed: reads of non-sensitive files, and writes to the current repo, temp dir, machine-local folders under
#      ~/.claude (context, worklogs, docs, plans, projects), permissions.additionalDirectories, and /add-dir paths.
set -u

block() {
  printf 'Blocked: %s\n' "$1" >&2
  exit 2
}

ask() {
  jq -cn --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $reason}}'
  exit 0
}

# Resolve `file://`, leading `~`, `.` and `..` as text, since the file may not exist yet.
normalize() {
  local path="${1#file://}"
  case "$path" in
    "~" | "~/"*) path="$HOME${path#\~}" ;;
  esac
  local part
  local -a parts kept=()
  IFS='/' read -r -a parts <<<"$path"
  for part in ${parts[@]+"${parts[@]}"}; do
    case "$part" in
      '' | .) ;;
      ..) [ "${#kept[@]}" -gt 0 ] && unset "kept[$((${#kept[@]} - 1))]" ;;
      *) kept+=("$part") ;;
    esac
  done
  [ "${#kept[@]}" -gt 0 ] || { printf '/\n'; return; }
  local IFS=/
  printf '/%s\n' "${kept[*]}"
}

command -v jq >/dev/null 2>&1 || block "jq is missing, so the file guard cannot check this call. Install jq."
input=$(cat)
jq -e . >/dev/null 2>&1 <<<"$input" || block "the hook input is not valid JSON."
tool_name=""
file_path=""
session_id=""
cwd=""
{
  IFS= read -r -d '' tool_name || true
  IFS= read -r -d '' file_path || true
  IFS= read -r -d '' session_id || true
  IFS= read -r -d '' cwd || true
} < <(jq -j '[
  (.tool_name // ""),
  (.tool_input.file_path // .tool_input.notebook_path // ""),
  (.session_id // ""),
  (.cwd // "")
] | map(tostring + "\u0000") | add' <<<"$input" 2>/dev/null || true)

project_dir="${CLAUDE_PROJECT_DIR:-$cwd}"
[ -n "$file_path" ] && [ -n "$project_dir" ] || block "the hook input has no file path or project directory."

file_path="${file_path#file://}"
case "$file_path" in
  /* | "~" | "~/"*) ;;
  *) file_path="$project_dir/$file_path" ;;
esac
file_path=$(normalize "$file_path")
project_dir=$(normalize "$project_dir")

# 1. Sensitive files, checked on reads and writes. Example env files hold no secrets.
base_name=$(basename "$file_path")
case "$base_name" in
  .env.example | .env.sample | .env.template) ;;
  .env | .env.*) block "$file_path is an environment file and stays out of the session. Read .env.example for variable names, or say what must change and stop; the user edits it." ;;
  .npmrc | .netrc | .envrc | .envrc.* | .git-credentials | .pypirc | .pgpass | .my.cnf | *.pem | *.key | *.p12 | *.pfx | *.jks | *.keystore | id_rsa* | id_ed25519* | id_ecdsa* | id_dsa* | *service-account*.json) block "$file_path is a credential file and stays out of the session. Ask the user." ;;
esac
case "$file_path" in
  "$HOME"/.ssh/* | "$HOME"/.aws/* | "$HOME"/.config/gh/hosts.yml | "$HOME"/.docker/config.json | "$HOME"/.kube/config) block "$file_path is a credential file and stays out of the session. Ask the user." ;;
esac
[ "$tool_name" != "Read" ] || exit 0

case "$base_name" in
  package-lock.json | pnpm-lock.yaml | yarn.lock | bun.lock | bun.lockb | Cargo.lock | go.sum | uv.lock | poetry.lock) block "$file_path is a lockfile. It changes only through the package manager; say what must change and stop." ;;
esac
case "$file_path" in
  */.git/*) block "$file_path is inside .git. Say what must change and stop." ;;
  */.claude/settings.json | */.claude/settings.local.json) block "$file_path is a Claude Code settings file. Say what must change and why, then stop; the user edits it." ;;
  */migrations/* | */migration/*) ask "$file_path is a migration. Approve only if you asked for this migration." ;;
esac

# 2. Location.
case "$file_path" in
  "$HOME/.claude"/context/* | "$HOME/.claude"/worklogs/* | "$HOME/.claude"/docs/* | "$HOME/.claude"/plans/* | "$HOME/.claude"/projects/*) exit 0 ;;
  "$HOME/.claude"/*) ask "$file_path is part of the installed setup; the next bash install.sh overwrites it. Approve for a one-off, or change it in the setup repo." ;;
esac
tmp_dir=$(normalize "${TMPDIR:-/tmp}")
allowed_dirs=("$project_dir" "$tmp_dir" "/private$tmp_dir" /tmp /private/tmp)
# A session launched in a monorepo package may still edit the repo root.
repo_root=$(git -C "$project_dir" rev-parse --show-toplevel 2>/dev/null || true)
[ -n "$repo_root" ] && allowed_dirs+=("$(normalize "$repo_root")")

add_allowed() {
  local dir="$1"
  [ -n "$dir" ] || return 0
  case "$dir" in
    /* | "~" | "~/"*) ;;
    *) dir="$project_dir/$dir" ;;
  esac
  allowed_dirs+=("$(normalize "$dir")")
}

for settings in "$HOME/.claude/settings.json" "$project_dir/.claude/settings.json" "$project_dir/.claude/settings.local.json"; do
  [ -f "$settings" ] || continue
  while IFS= read -r dir; do
    add_allowed "$dir"
  done < <(jq -r '.permissions.additionalDirectories // [] | .[]' "$settings" 2>/dev/null)
done

added_this_session="${TMPDIR:-/tmp}/claude-write-allow-${session_id}"
if [ -n "$session_id" ] && [ -f "$added_this_session" ]; then
  while IFS= read -r dir; do
    add_allowed "$dir"
  done <"$added_this_session"
fi

for allowed in "${allowed_dirs[@]}"; do
  case "$file_path" in
    "$allowed" | "$allowed"/*) exit 0 ;;
  esac
done

ask "$file_path is outside the working directories. Approve this write, or run /add-dir $(dirname "$file_path") to allow the directory for this session."
