# Claude Code

## What the installer does

Replaces `~/.claude/CLAUDE.md`, `rules/`, `stacks/`, `hooks/`, every skill and agent that exists in this repo, and every key of `~/.claude/settings.json` that this repo's `settings.json` sets (`permissions.allow`, `permissions.ask`, `permissions.deny`, and `statusLine` whole, and its own entries in `hooks`); a key removed here is removed there on the next run. Everything else in `~/.claude/` is untouched: `context/`, `worklogs/`, `docs/`, synced and hand-made skills and agents, `projects/`, credentials, and every other settings key, including `permissions.additionalDirectories`. Backs up the owned paths to `~/.claude-setup-backups/` and keeps the last 5. Safe on a fresh machine and on one with an existing setup. Edit this repo, rerun; never hand-edit the owned paths.

## Install on any machine

Requires Claude Code and `jq`. Every machine that writes TypeScript also needs `typescript-language-server` with TypeScript 6; the install command is in the Setup table of `DO-THIS-WHEN.md`.

```bash
git clone <this repo> ~/dev/claude-setup
cd ~/dev/claude-setup
bash install.sh
```

Rerun after every pull or edit. `bash verify.sh` installs into a throwaway HOME and checks every piece; it touches nothing else.

## Omarchy

Omarchy links `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` to one shared file, `~/.agents/AGENTS.md`. `install.sh` replaces that link with a regular `CLAUDE.md` and leaves the shared file alone. Hooks that other tools added, such as herdr's, are kept.

On Omarchy, run this on the first install:

```bash
bash install.sh
herdr integration install claude
```

Check it:

```bash
ls -l ~/.claude/CLAUDE.md  # a regular file, not a link
ls -l ~/.claude/skills | grep omarchy  # links into /usr/share/omarchy
herdr integration status | grep claude # current
```

- **Omarchy skills:** the installer leaves their links alone. If any are missing, run `omarchy-agent-skills-link`.
- **After choosing Claude as the default agent, or installing it, through Omarchy:** Omarchy links `CLAUDE.md` to the shared file again. It keeps this setup's version as `~/.claude/CLAUDE.md.bak`, or moves it into `~/.agents/AGENTS.md` if that file had no rules yet. Run the two commands again, then open `~/.agents/AGENTS.md` in an editor and delete any of these rules that ended up there. Do not use `omarchy agent instructions --edit` for this: it links the file again.
- **Resume and usage stats:** `CLAUDE_CODE_SKIP_PROMPT_HISTORY` in `settings.json` stops transcripts being saved, so new sessions cannot be resumed and the Omarchy agents panel has no transcripts to count. `cleanupPeriodDays: 1` deletes older ones after a day. To have both features, remove both keys from this repo's `settings.json` and rerun.
- **Editing Omarchy config:** Claude asks before each edit in `~/.config`. To stop that, add `~/.config` to `permissions.additionalDirectories`, as in "Writing outside the current repo".
- **`omarchy-contribute`:** the guards block `git commit` and `git push`, so run those yourself.

## What loads when

- `global.md`, installed as `~/.claude/CLAUDE.md`: every session, every machine. Judgement rules only, under 100 lines.
- `rules/*.md`: when Claude touches a matching file (`paths` in the frontmatter). JavaScript and TypeScript, TypeScript types, React, Rust, tests, security.
- `stacks/*.md`: at session start, chosen from `package.json` and `Cargo.toml` dependencies across the repo (including nested workspaces), because a `.tsx` screen and a `.tsx` web component look the same. React Native, Next.js, React Router, NestJS, TanStack, Tailwind, Web Accessibility, Web Platform, Tokio, Axum, SQLx, Clap. Web DOM accessibility and web-platform rules load only on web repos, never pure React Native.
- `hooks/`: deterministic. Before any compaction, manual or automatic, tell the summary what to keep (including invariants) and give it the real git state. Snapshot the repo and baseline diff at each prompt, and when the turn ends run the slop scan before formatting against only the lines added this turn, then format, lint, and typecheck everything changed, scoped to changed monorepo packages and changed Rust crates (`rustfmt` and `cargo clippy -p`). Hold non-test additions to 150 net-positive added lines, 8 files, and fewer than 3 new files (test files and net-negative refactors are never penalized). Scan added lines for AI typographic punctuation (and non-ASCII in prose), empty catches, debug output, lint and type suppressions, `any`, `as unknown as`, focused or skipped tests, comments narrating the change, commented-out code, new `TODO`, `FIXME`, or `XXX` markers, `todo!` or `unimplemented!`, Tailwind classes removed in v4, and removed test assertions; in a turn over budget, also new classes, types, exports, and `try` blocks. Block reading or writing env and credential files, writing lockfiles, `.git/`, and settings files, every git command that stages, stashes, commits, or pushes (and `gh pr merge`), and every command that asks for a password (`sudo`, `pkexec`); prompt before migrations, wrapped dependency/destructive commands, and writes outside the working directories; inject the repo context at start. On a ticket branch, log each reply and save the final plan to the ticket's notes, where the repo turns it on.
- Skills with `disable-model-invocation: true` cost nothing until you type them.

## Writing outside the current repo

A write outside the current repo prompts you, with the path and the reason, in every permission mode including auto. Approve it once and it happens. To stop the prompts:

- This session: `/add-dir /path/to/other-repo`.
- Every session on this machine: add the path to `permissions.additionalDirectories` in `~/.claude/settings.json`. The installer preserves it.

```bash
jq '.permissions.additionalDirectories = ["/path/to/bff", "/path/to/handoffs"]' \
  ~/.claude/settings.json > /tmp/s && mv /tmp/s ~/.claude/settings.json
```

Env files, credential files, lockfiles, anything under `.git/`, and Claude Code settings files stay blocked everywhere; you edit those by hand. A migration prompts, so approve it only when you asked for one. The installed setup under `~/.claude` prompts with a warning that the next `bash install.sh` overwrites it: it changes here, then `bash install.sh`. Destructive commands (`rm -rf`, `git reset --hard`, `git clean`, `git rebase`, and the like) prompt before they run.

## Logging replies and saving plans to ticket notes

In a repo with ticket branches, `hooks/ticket-log.sh` appends each of Claude's replies to `Tickets/<ticket id>/Log YYYY-MM-DD.md`, under a heading with the local date and time. Turn it on per repo by adding the folder named `Tickets`, as an absolute path, to `permissions.additionalDirectories` in the main checkout's `.claude/settings.local.json`; subfolders and worktrees use the same file:

```json
{ "permissions": { "additionalDirectories": ["/path/to/Project/Tickets"] } }
```

The ticket id is the first `ABC-123` style token in the branch name, and its folder must already exist. Otherwise, in every repo without the entry, and when two `Tickets` folders both have the ticket, nothing is written. On a ticket branch, the first reply of the session then shows a message naming what is missing; that reply is not logged, and logging starts with the next one after you fix it. The script only appends to that note, and a failed write shows a warning.

A plan that starts with `# Plan: ABC-123` and ends with `Open questions: none`, as `/ac` writes it, is also saved to `ABC-123 Spec.md` in the same folder. The first one goes below whatever the note has. Each later plan for that ticket replaces the old one, from its `# Plan: ABC-123` line to its `Open questions: none` line, and nothing else, so keep those two lines and write your own text above or below them. A plan with open questions is never saved. When a plan cannot be saved, a warning says why.

Give each repo its own project's `Tickets` folder: when two projects share a ticket id, this entry alone decides which one is written. The entry also lets Claude itself read and write in that `Tickets` folder without asking, like any other entry there.

## A repo that already has a `.claude` folder

`git ls-files .claude` shows existing files, leave them; they load alongside yours and `/map` reads a repo `CLAUDE.md` rather than repeating it. Untracked `settings.local.json` holds past "don't ask again" answers and any `permissions.additionalDirectories` you added for that repo by hand; deleting it drops both. If a repo `CLAUDE.md` has the same rules I do, delete my lines.

## Verify

In a TypeScript repo, run `claude`:

- `/context all`: `~/.claude/CLAUDE.md` listed; no rule files yet.
- Have Claude read a `.tsx`; `/context all` again: the javascript, typescript, and react rules are listed (web accessibility and web platform load via `SessionStart` on web repos).
- `/hooks`: SessionStart (three), UserPromptSubmit, PreToolUse (three), PostToolUse, Stop (two), MessageDisplay, PreCompact, SessionEnd, DirectoryAdded under User settings. `/permissions`: allow and ask lists.
- `/` shows `ac`, `audit`, `continue`, `debug`, `design`, `design-doc`, `handoff`, `log`, `map`, `note`, `pr`, `review`.
- Ask for an unused variable in a `.ts` file: Claude receives the lint output and removes it.
- Ask for a string assigned to a number: ending the turn surfaces the `tsc` error.
- Ask Claude to edit a file in another repo: a permission prompt names the path and `/add-dir`.
- Ask for a change that is plainly more than 150 lines, or ask for three new files: ending the turn surfaces the budget message and Claude deletes or justifies each addition before it stops.
- `/doctor prompt-audit`: no contradictions between `CLAUDE.md`, rules, skills, and agents.

## First session in any repo

```
/map
```

or with facts Claude cannot find:

```
/map backend is /path/to/bff; never call the services behind it directly
```

Read the file it shows. Fix anything wrong with `/note` or by editing `~/.claude/context/<repo>.md` directly; the installer never touches it. From the next session on, it is injected at start.

## Daily use

**Any task.** Type it. Claude plans first when the change spans files or the approach is uncertain, and skips the plan when the diff fits in one sentence. Force plan mode with `Shift+Tab`. Ending a turn triggers format, lint, and typecheck if code changed.

**A ticket.** `/ac ABC-123 ticket:` then paste the criteria on the same line, then Enter. Claude reads what the AC touches, lists `TODO`s, gives a phased plan, batches questions with defaults, stops. Answer, and it replies with a new full plan until no question is left; that plan is saved to the ticket's `ABC-123 Spec.md` note where the repo has a `Tickets` entry. Stay out of plan mode here: a plan shown in its dialog may not be saved. Approve. To change the plan after that, say so: Claude makes the change and carries on from where it was, asking only what it cannot decide. When Claude finds the plan itself is wrong, it stops, says what and why, and waits for one approval. Either way the reply that ends the phase carries the updated plan, which updates the note; the last phase always does, with every phase marked `done`. "Yes, but use X" approves the plan with that change, and "next phase" without review numbers means none of them. Work that is not the branch's ticket gets a plan without the ticket id, so it never replaces the ticket's plan. After each phase: lint and typecheck run, existing tests run, evidence, a cold `reviewer` pass on the phase (skipped when the plan was one sentence and under 20 lines changed), one commit message ending in `(ABC-123)`, you approve review items by number, "next phase" or corrections. Claude never commits.

**Review.** `/review` reviews every file changed since the default branch (origin's `HEAD`, else `main`, `master`, or `develop`) plus uncommitted changes, like a PR review: defects only, over-engineering included, each one verified against the code, at most ten. `No findings.` is the normal result for sound work. Approve by number; it applies only those. The bundled `/code-review [low|medium|high|xhigh]` is a second opinion that also checks `CLAUDE.md` rules and leaves out nits on Opus 5.5; `--fix` applies its findings, and only `ultra` costs money. The bundled `/simplify` hunts for reuse and may extract shared code; the deletion pass is `/review`.

**Stopping for the day mid-plan.** `/continue /path/to/handoffs/ABC-123.md`, or `/continue` alone to print it in the reply. It writes a document with the task, each phase's status, decisions, what is verified, and the exact next action. The plan itself stays in the ticket's spec note, which the document points to; without one, the document carries the whole plan. The note is read again each time, so a plan you edited there is the one that counts, and an edit made after `/continue` is noticed when you resume. Next session, in the same repo: `/ac` and paste the document. It reads the approved plan from there and starts at the next action, with no new plan and no questions. If a session ended without `/continue`, paste the plan from the ticket's spec note into `/ac` instead: it checks each phase against the code and carries on from the first unfinished one. The folder must be writable: `/add-dir` it, or put it in `additionalDirectories`.

**A change that needs other repos.** `/handoff /path/to/handoffs`, or `/handoff` alone to print them in the reply. From the AC and the plan it already knows which repos must change and what each must provide; it reads each target through `explorer` and fills a verified contract, one handoff per repo. A folder gets one file per repo, `Handoff <repo> YYYY-MM-DD.md`; a path ending in `.md` gets them all in that file. It asks before overwriting, and the folder must be writable, as for `/continue`. Open a session in each repo and paste its handoff into `/ac`. Own plan, own review, own commit messages. Code against a contract only after it landed.

**A bug, no ticket.** `/debug <symptom, trace, file>`. Reproduce, hypothesis, one change, root cause, verify, commit message.

**Pointing at files.** Once: `@path` in the message. Every session in this repo: `/note` a pointer, never the content. Still point at things Claude cannot discover (tickets, specs, meeting decisions); the goal is never to point twice.

**Something worth keeping.** `/note it` (repo fact), or edit this repo and rerun the installer. A new house convention for JavaScript or TypeScript goes under `## Conventions` in `rules/javascript.md`.

**End of session.** `/log`, or `/log <focus>`, adds an entry to the repo's worklog in `~/.claude/worklogs/`. Nothing else writes there; the ticket's daily log note is separate and automatic.
