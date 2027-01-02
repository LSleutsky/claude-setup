# Claude Code setup

Global Claude Code configuration for macOS and Linux. Start with `/ac` for a ticket or `/debug` for a bug. Claude proposes a plan, makes one verified change at a time and suggests a commit message. You choose the fixes and commit.

[Working agreement](global.md) | [Settings](settings.json)

## Working rules

- Make the smallest complete change. Reuse existing code and justify new files, abstractions and dependencies against the acceptance criteria.
- Check facts in the repo and installed tools. Unanswered decisions stay open and block dependent work.
- Follow the project's `AGENTS.md` and `CLAUDE.md` for structure, style, tests and builds. Global rules govern scope, workflow, commits and security unless the project is stricter.

## Install

Install Claude Code, Bash, Git and `jq`. Install the language servers you use and verify they are on your PATH.

- TypeScript (the plugin needs `tsserver`): `npm install -g typescript-language-server typescript@6`, then `command -v typescript-language-server tsserver`.
- Rust: `rustup component add rust-analyzer`, then `rust-analyzer --version`.

```bash
git clone https://github.com/LSleutsky/claude-setup.git ~/dev/claude-setup
cd ~/dev/claude-setup
bash install.sh
```

**Before installing**, check [install.sh](install.sh). It replaces `~/.claude/CLAUDE.md`, the rules and stacks directories, managed hooks, skills and agents. It merges settings, replacing the allow, ask and deny lists and status line. It preserves additional directories, project notes and unrelated skills.

**Omarchy** replaces the Claude instructions with a shared link when you select Claude as default. Rerun the installer, then `herdr integration install claude` if you use herdr. Check that `~/.claude/CLAUDE.md` is a regular file and remove any copied Claude rules from `~/.agents/AGENTS.md` directly. Restore missing skill links with `omarchy-agent-skills-link`.

## Work a ticket

1. Run `/ac ABC-123 ticket: <acceptance criteria>`. Answer open questions, then approve the complete plan separately.
2. Claude implements one phase. When requested or customary in the repo, it runs a focused behavioral test, confirms the expected failure, makes the smallest fix and reruns the test. Without automated coverage, it exercises the same scenario before and after and reports any verification gap.
3. Claude runs relevant tests and requests an independent review. It skips review only for a one-sentence plan with fewer than 20 confirmed changed lines, counting additions and deletions against HEAD plus non-ignored untracked lines.
4. Choose numbered findings or reply `none`. Commit the result yourself and tell Claude when to start the next phase.

Optional independent checks are manual. Give [Antigravity](https://github.com/LSleutsky/antigravity-setup) the criteria and proposed plan for `/challenge` before approval. Give [Codex](https://github.com/LSleutsky/codex-setup) the criteria, approved plan and completed phase for `$review` before committing.

## Skills

| Task | Commands |
| --- | --- |
| Plan and implement | `/design`, `/ac` |
| Investigate and review | `/debug`, `/audit`, `/review` |
| Keep project knowledge | `/map`, `/note`, `/log` |
| Resume or coordinate across repos | `/continue`, `/handoff` |
| Document and prepare a PR | `/design-doc`, `/pr` |

For a bug, [debug](skills/debug/SKILL.md) reproduces and minimizes the failure, tests one hypothesis at a time and reruns the original scenario. After three wrong hypotheses, Claude stops and asks a question about their shared assumption.

For changes across repos, run `/handoff <path>` or use `/handoff` to print the handoffs. In each target repo, paste its handoff after `/ac`.

For a separate ticket, run `claude --worktree` or create a worktree with `git worktree add -b ABC-123 ../project-ABC-123`.

## Agents

[Explorer](agents/explorer.md) traces code, [researcher](agents/researcher.md) checks external sources and [runner](agents/runner.md) runs builds and tests. [Architect](agents/architect.md) audits structure and [reviewer](agents/reviewer.md) checks diffs. [Docwriter](agents/docwriter.md) maintains design docs and [pr-writer](agents/pr-writer.md) drafts PR descriptions.

## Automatic checks

At startup Claude loads saved project context and [framework guidance](hooks/stack-rules.sh) selected from dependencies. [File rules](rules/) load on matching paths.

[Turn start](hooks/turn-start.sh) and [stop check](hooks/stop-check.sh) share a [snapshot helper](hooks/turn-snapshot.sh). It records content IDs so shell edits can be detected even when line counts stay the same.

Before formatting, the stop hook scans changes for issues such as empty catches, suppressed errors and removed assertions. It then runs applicable formatting, lint, type and Clippy checks.

The hook asks Claude to trim or justify a turn with over 150 added lines when additions exceed removals, over 8 files touched, or 3 or more new files. Tests and lockfiles are excluded. After two blocked stops, the last fix needs manual verification.

## Permissions

The [shell](hooks/bash-guard.sh) and [file](hooks/file-guard.sh) guards restrict credentials, Git mutations, privileged commands and edits to lockfiles and settings. Migrations, destructive commands and writes outside approved directories can prompt for approval.

Use `/add-dir /path/to/repo` for this session or `permissions.additionalDirectories` in `~/.claude/settings.json` for this machine.

## Project and ticket notes

Run `/map` in a new repo. Check `~/.claude/context/<repo>.md` and correct it with `/note`. For unfinished work, save `/continue <path>` and paste the document into `/ac` next session.

Use `/compact` to shorten the current conversation. To correct a wrong turn, use `/rewind` and choose what to restore. To start fresh, save a continuation first, then run `/clear` and resume with `/ac`. Resolve any open decisions before continuing the affected work.

To enable [ticket logging](hooks/ticket-log.sh), merge this entry into the main checkout's `.claude/settings.local.json` (*I recommend Obsidian*). It also grants read and write access to that directory.

```json
{ "permissions": { "additionalDirectories": ["/path/to/notes/Project/Tickets"] } }
```

The first ticket ID on the branch must match exactly one existing folder, such as `Tickets/ABC-123/`. Replies append to `Log YYYY-MM-DD.md`.

**Keep personal notes separate.** A plan ending in `Open questions: none` can be saved before approval. Each save replaces the body of `ABC-123 Spec.md`, preserving only the top properties block.

## Verify and update

Run `bash verify.sh` to test the installer and hooks in a temporary home directory. In a fresh Claude session, check `/context all`, `/hooks`, `/permissions` and the skill menu. Read a TSX file and check that React and TypeScript rules appear.

Edit this repo and rerun `bash install.sh` after changes or pulls. The installer keeps five backups in `~/.claude-setup-backups/`.
