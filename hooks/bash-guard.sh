#!/usr/bin/env bash
# PreToolUse hook (Bash). Covers what the Read deny rules and file-guard.sh cannot see inside a shell command:
#
#   Blocked (exit 2, stderr to Claude):
#   - Any use of a real env file or a credential file (npmrc, netrc, envrc, git and gh credentials, docker and kube configs, ~/.ssh, ~/.aws, pem/p12/pfx/jks/keystore files, SSH keys, service-account JSONs), and shell writes to lockfiles, migrations, .git internals and Claude Code settings files.
#   - Git commands that stage, stash, commit, or push, including the ones that commit under another name (merge, pull, revert, cherry-pick, am) and ones behind global options or a wrapper (`git -C . commit`, `bash -c "git push"`), and `gh pr merge`.
#   - Commands that ask for the user's password (`sudo`, `pkexec`, `su`, `passwd`, AUR helpers), because failed attempts lock the account.
#   Asked (JSON permissionDecision "ask"): wrapped/chained dependency installs, publishes, recursive deletes, and destructive git commands that prefix rules miss.
set -u

block() {
  printf 'Blocked: %s\n' "$1" >&2
  exit 2
}

ask() {
  jq -cn --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $reason}}'
  exit 0
}

command -v jq >/dev/null 2>&1 || block "jq is missing, so the shell guard cannot check this command. Install jq."
command=$(jq -r '.tool_input.command // empty' 2>/dev/null) || block "the hook input is not valid JSON."
[ -n "$command" ] || exit 0
matches() { printf '%s' "$command" | grep -Eq "$1"; }

# An env or credential file path anywhere in the command blocks, including inside quotes, after `--flag=`, and in inline code.
# Example env files hold no secrets; reading them is fine, copying one to a real env file is the user's job.
# A name is a path only when nothing before it makes it part of a longer word (`process.env`), a glob (`*.env`) or a regex (`\.env`).
path_start='(^|[^[:alnum:]_.*\\-])'
without_examples=$(printf '%s' "$command" | sed -E 's#\.env\.(example|sample|template)($|[^[:alnum:]_.-])#\2#g')
if printf '%s' "$without_examples" | grep -Eq "$path_start"'\.env($|[^[:alnum:]_-])'; then
  block "env files hold secrets and stay out of the session. Read .env.example for variable names, or ask the user."
fi
if matches "$path_start"'(\.(npmrc|netrc|envrc(\.[^[:space:]"'"'"']*)?|git-credentials|pypirc|pgpass|my\.cnf|config/gh/hosts\.yml|docker/config\.json|kube/config)($|[^[:alnum:]_.-])|\.(ssh|aws)/)' ||
  matches '(\.(pem|p12|pfx|jks|keystore)|id_(rsa|ed25519|ecdsa|dsa)[[:alnum:]_.-]*|service-account[^[:space:]"'"'"'/]*\.json)($|[^[:alnum:]_.-])'; then
  block "credential files hold tokens and stay out of the session. Ask the user."
fi

git_command='(^|[^[:alnum:]_.-])git([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|--?[[:alnum:]-]+(=[^[:space:]]+)?))*[[:space:]]+'
word_end='($|[^[:alnum:]_-])'
if matches "$git_command"'(add|stage|rm|mv|commit|commit-tree|push|stash|merge|pull|revert|cherry-pick|am|update-index)'"$word_end" ||
  matches '(^|[^[:alnum:]_.-])gh[[:space:]]+pr[[:space:]]+merge'"$word_end"; then
  block "staging, stashing, committing, merging, pulling, and pushing are the user's. Reply with the commit message and stop."
fi

if matches '(^|[^[:alnum:]_./-]|bin/)(sudo|sudoedit|pkexec|su|doas|run0|passwd|chsh|paru|yay)($|[^[:alnum:]_.-])'; then
  block "commands that ask for the user's password are the user's. Reply with the exact command for the user to run and stop."
fi

protected='(package-lock\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lockb?|Cargo\.lock|go\.sum|uv\.lock|poetry\.lock|(^|[[:space:]"'"'"'/>])migrations?/|(^|[[:space:]"'"'"'/>])\.git(/|[[:space:]"'"'"']|$)|\.claude/settings(\.local)?\.json)'
write_cmds='(^|[^[:alnum:]_-])(rm|mv|cp|tee|truncate|dd|touch|ln|rsync|unlink|patch|chmod|chown)[[:space:]]|sed[[:space:]]+(-[^[:space:]]+[[:space:]]+)*-(-in-place|[[:alnum:]]*i)|perl[[:space:]]+-[[:alnum:]]*i|(node|deno|bun|python[0-9.]*|ruby|perl)[[:space:]]+(--eval|--print|-[[:alnum:]]*[ecp])([[:space:]]|$)'
redir_protected='[^0-9&=-]>[[:space:]]*>?[[:space:]]*["'"'"']?[^[:space:]"'"'"']*'"$protected"
# A redirect to /dev/null writes nothing; a redirect targeting another file does not write the protected path.
without_devnull=$(printf '%s' "$command" | sed -E 's#>[[:space:]]*/dev/null##g')
if matches "$protected" && { printf '%s' "$without_devnull" | grep -Eq "$write_cmds" || printf '%s' "$without_devnull" | grep -Eq "$redir_protected"; }; then
  block "lockfiles, migrations, .git internals and Claude Code settings files change only through their own tool or by the user. Say what must change and stop."
fi

if matches '(^|[^[:alnum:]_./-])(npm[[:space:]]+(install|i|uninstall|publish)|(pnpm|yarn)[[:space:]]+(add|install|remove|publish)|bun[[:space:]]+(add|install|i|remove|rm|update|publish)|vp[[:space:]]+(install|i|add|remove|rm|un|uninstall|update|up|publish)|pip[0-9.]*[[:space:]]+install|uv[[:space:]]+(add|remove|sync|publish)|poetry[[:space:]]+(add|remove|install|update|publish)|cargo[[:space:]]+(add|remove|install|update|publish)|go[[:space:]]+get)'"$word_end"; then
  ask "This changes dependencies or publishes. Approve only if the plan names it."
fi
if matches '(^|[^[:alnum:]_.-])rm([[:space:]]+-[^[:space:]]+)*[[:space:]]+(-[[:alnum:]]*[rR][[:alnum:]]*|--recursive)'"$word_end" ||
  matches '(^|[^[:alnum:]_.-])find[[:space:]].*[[:space:]]-delete($|[^[:alnum:]_-])'; then
  ask "This deletes files."
fi
if matches "$git_command"'(reset|clean|restore|rebase|branch[[:space:]]+-D|tag[[:space:]]+-d|checkout[[:space:]]+([^-][^[:space:]]*[[:space:]]+)?(--|\.))($|[^[:alnum:]_./-])'; then
  ask "This discards or rewrites work."
fi

exit 0
