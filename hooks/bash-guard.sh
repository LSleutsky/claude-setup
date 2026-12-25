#!/usr/bin/env bash
# PreToolUse hook (Bash). Covers what the Read deny rules and write-guard.sh cannot see inside a shell command:
#
#   - Any use of a real env file or a credential file (npmrc, netrc, envrc, git and gh credentials, docker and kube configs, ~/.ssh, ~/.aws, pem and p12 files, SSH keys), and shell writes to lockfiles, migrations, .git internals and Claude Code settings files.
#   - Git commands that stage, stash, commit, or push, including the ones that commit under another name (merge, pull, revert, cherry-pick, am) and ones behind global options or a wrapper (`git -C . commit`, `bash -c "git push"`), which the deny rules do not match.
#   - Commands that ask for the user's password (`sudo`, `pkexec`, `su`, `passwd`, AUR helpers, and the shell aliases that hide `sudo`), because failed attempts lock the account.
#
# Exit 2 blocks and shows stderr to Claude.
set -u

block() {
  printf 'Blocked: %s\n' "$1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || block "jq is missing, so the shell guard cannot check this command. Install jq."
command=$(jq -r '.tool_input.command // empty' 2>/dev/null) || block "the hook input is not valid JSON."
[ -n "$command" ] || exit 0

# An env or credential file path anywhere in the command blocks, including inside quotes, after `--flag=`, and in inline code.
# Example env files hold no secrets; reading them is fine, copying one to a real env file is the user's job.
# A name is a path only when nothing before it makes it part of a longer word (`process.env`), a glob (`*.env`) or a regex (`\.env`).
path_start='(^|[^[:alnum:]_.*\\-])'
without_examples=$(printf '%s' "$command" | sed -E 's#\.env\.(example|sample|template)($|[^[:alnum:]_.-])#\2#g')
if printf '%s' "$without_examples" | grep -Eq "$path_start"'\.env($|[^[:alnum:]_-])'; then
  block "env files hold secrets and stay out of the session. Read .env.example for variable names, or ask the user."
fi
if printf '%s' "$command" | grep -Eq "$path_start"'(\.(npmrc|netrc|envrc|git-credentials|config/gh/hosts\.yml|docker/config\.json|kube/config)($|[^[:alnum:]_.-])|\.(ssh|aws)/)' ||
  printf '%s' "$command" | grep -Eq '(\.(pem|p12)|id_(rsa|ed25519)[[:alnum:]_.-]*)($|[^[:alnum:]_.-])'; then
  block "credential files hold tokens and stay out of the session. Ask the user."
fi

if printf '%s' "$command" | grep -Eq '(^|[^[:alnum:]_.-])git([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|--?[[:alnum:]-]+(=[^[:space:]]+)?))*[[:space:]]+(add|stage|rm|mv|commit|commit-tree|push|stash|merge|pull|revert|cherry-pick|am|update-index)($|[^[:alnum:]_-])'; then
  block "staging, stashing, committing, merging, pulling, and pushing are the user's. Reply with the commit message and stop."
fi

if printf '%s' "$command" | grep -Eq '(^|[^[:alnum:]_./-]|bin/)(sudo|sudoedit|pkexec|su|doas|run0|passwd|chsh|paru|yay|pacdel|packill|pacwipe|pacupdate)($|[^[:alnum:]_.-])'; then
  block "commands that ask for the user's password are the user's. Reply with the exact command for the user to run and stop."
fi

protected='(package-lock\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lockb?|Cargo\.lock|go\.sum|uv\.lock|poetry\.lock|(^|[[:space:]"'"'"'/])migrations?/|(^|[[:space:]"'"'"'/])\.git(/|[[:space:]"'"'"']|$)|\.claude/settings(\.local)?\.json)'
writes='(^|[^[:alnum:]_-])(rm|mv|cp|tee|truncate|dd|touch|ln|rsync|unlink|patch|chmod|chown)[[:space:]]|sed[[:space:]]+(-[^[:space:]]+[[:space:]]+)*-(-in-place|[[:alnum:]]*i)|perl[[:space:]]+-[[:alnum:]]*i|(node|deno|bun|python[0-9.]*|ruby|perl)[[:space:]]+(--eval|--print|-[[:alnum:]]*[ecp])([[:space:]]|$)|[^0-9&=-]>'
# A redirect to /dev/null writes nothing, so it must not turn a read of a protected path into a block.
if printf '%s' "$command" | grep -Eq "$protected" && printf '%s' "$command" | sed -E 's#>[[:space:]]*/dev/null##g' | grep -Eq "$writes"; then
  block "lockfiles, migrations, .git internals and Claude Code settings files change only through their own tool or by the user. Say what must change and stop."
fi

exit 0
