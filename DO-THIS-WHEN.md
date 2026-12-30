## Setup

| When | Why | Command |
|---|---|---|
| New machine | Build `~/.claude` from this repo | `git clone <repo> ~/dev/claude-setup && cd ~/dev/claude-setup && bash install.sh` |
| Every new machine | The TypeScript LSP plugin needs `typescript-language-server` on PATH, or it silently does nothing. It runs on `tsserver`, which TypeScript 7 no longer ships, so TypeScript stays on 6 | `npm install -g typescript-language-server typescript@6`, then `command -v typescript-language-server tsserver` prints two paths |
| New machine | The Rust LSP plugin needs `rust-analyzer` on PATH | `rustup component add rust-analyzer` |
| Work machine | Read and write sibling repos and the handoff folder without prompts | `jq '.permissions.additionalDirectories = [...]' ~/.claude/settings.json` |
| Work repo with ticket notes | Append Claude's replies to the ticket's `Log YYYY-MM-DD.md` and keep its final `/ac` plan in `ABC-123 Spec.md` | add that project's own `/path/to/Project/Tickets` to `permissions.additionalDirectories` in the repo's `.claude/settings.local.json` |
| After any edit to this repo | Push the change to `~/.claude` | `bash install.sh` |
| Something seems ignored | See what loaded and what is registered | `/context` `/hooks` `/permissions` |
| Rules feel contradictory | Audit every instruction file | `/doctor prompt-audit` |

## Repo

| When | Why | Command |
|---|---|---|
| First session in a repo | Learn it once, store it outside the repo | `/map` or `/map <facts Claude cannot see>` |
| Repo changed shape | Refresh the map; notes survive | `/map` |
| Learned something durable | One line into the context file | `/note <fact>` |
| End of session | Record done, decided, encountered, open | `/log` or `/log <focus>` |
| A feature landed, or a TDD is due | Regenerate the design doc from the code | `/design-doc` |

## Work

| When | Why | Command |
|---|---|---|
| Starting a ticket | Plan, phases, one commit message each, tagged with the ticket | `/ac ABC-123 ticket: <paste criteria>` |
| Reviewing an `/ac` plan | Every answer or change gets a new full plan; the one with no open questions is saved to the ticket's spec note | answer the questions, or say what to change; approve when it is right |
| Changing an approved `/ac` plan | Your request is the approval; Claude carries on from where it was, and the spec note is updated when the phase ends | say what to change |
| Claude says the approved plan is wrong | It stopped before departing from it; nothing is written until you answer | approve the proposed change, or say what to do instead |
| Reviewing a plan in plan mode | Edit it directly instead of describing changes | `Ctrl+G` |
| After a UI phase | Prove it works at runtime, not just in types | `/run` |
| Before a PR with more than one `/ac` phase, or a branch not built with `/ac` | Cold defect review of everything since the default branch, approve fixes by number | `/review` |
| Before a PR that touches auth, sessions, or input handling | Focused security pass over the branch's changes | `/security-review` |
| Writing the PR | Short human description, diff stays out of context | `/pr` |
| A bug, no ticket | Fix by sequence, not by guessing | `/debug <symptom, trace, file>` |
| Quick question mid-task | Answer never enters history | `/btw <question>` |
| Need a fact from docs or the web | Sourced claims only, pages stay out of your session | ask; `researcher` runs it |

## Stopping and resuming

| When | Why | Command |
|---|---|---|
| Day ends mid-plan, or a phase is committed and context is past 50% | Write everything the next session needs | `/continue <path>` |
| Mid-phase, over about 75%, and `/continue` is not practical | `hooks/pre-compact.sh` tells the summary what to keep, here and when compaction runs by itself at about 92% | `/compact`, plus anything unusual to keep |
| Next session | Pick up at the exact next action, no questions | `/ac <paste the Continue document>` |
| Claude must write to another repo or the handoff folder this session | Approve the prompt once, or unlock the directory for the session | approve, or `/add-dir <path>` |

## Across repos

| When | Why | Command |
|---|---|---|
| Need facts from another repo | `explorer` reads it; code stays out of your session | ask, naming the repo |
| Ticket needs a change elsewhere | One standalone handoff per repo, contract verified in that repo | `/handoff <path>`, or `/handoff` to print, then in each repo `/ac <paste>` |
| Two tickets at once | Same context, separate worklog entries | `git worktree add ../<repo>-<branch> -b <branch>` or `claude --worktree` |

## Decisions

| When | Why | Command |
|---|---|---|
| Greenfield | One-page design with invariants; slice 1 goes to `/ac` | `/design <what you want>` |
| A module has absorbed several tickets, or you inherit a repo | Cold look at the shape, not a diff | `/audit [path]` |

## Corrections

| When | Why | Command |
|---|---|---|
| Same correction twice in a session | Context is polluted with failed attempts | `/clear`, then `/ac` again plus one line on what not to do |
| Claude went the wrong way once | A correction leaves the failed attempt in context | `/rewind` to before that prompt (restores conversation and files) and rephrase |
| Wrong everywhere, not just this repo | The rule belongs to you, not the repo | one sentence in `global.md` or the matching `rules/` file, `bash install.sh` |
| A new JS or TS house convention | Lives with the language rules | a bullet under `## Conventions` in `rules/javascript.md`, `bash install.sh` |
| Monthly | Keep every file earned | delete unflagged rules, stale notes, unused skills (`/skill-doctor`) |
