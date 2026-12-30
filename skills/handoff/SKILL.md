---
name: handoff
description: Write or print the standalone handoff for every other repo this work needs a change in, each to paste into /ac in a session there. Manual only.
disable-model-invocation: true
argument-hint: "[absolute path to write, a folder or an .md file; omit to print the handoffs in the reply]"
allowed-tools: Read Write
---

Write to: $ARGUMENTS

- This repo: !`~/.claude/hooks/repo-key.sh`
- Path: !`git rev-parse --show-toplevel`
- Branch: !`git branch --show-current`

## Task

This session already knows which repos must change and what each must provide: the acceptance criteria, the approved plan, and every point where this repo's work cannot proceed without a change elsewhere. Write one handoff per target repo from that. Never ask which repo or what it must provide.

For each target, read it through `explorer` until every field below is filled from its code and from this session. If a field still cannot be filled, ask the user once, in one message covering every target, with your default for each; never guess in a handoff.

Shape, every section present:

````markdown
# Handoff: <one-line change>
Target repo: `<name>` at `<absolute path>`, base branch `<its default branch>`
Requested by: `<this repo>` for <ticket id or none>: <one-line task summary>
Lands after: <the handoff that must land first, by title, or nothing>
Commit messages: `type(scope): what changed (<ticket id>)`, one line, no body

## Why
<what this repo needs and cannot do without it, two sentences max>

## Contract
<method and route, or function, or event name>
```ts
<request, response and error types, verbatim as this repo will code against them>
```
- `<field>`: <what it means, its format or unit, and when it is null or absent>, one line per field
- `<error>`: <its status and the condition that produces it>, one line per error
<auth, pagination, ordering, idempotency: whatever else the caller depends on, one line each>

## Decisions
- <a choice already made about this contract, and why>, one per line; the target does not reopen these

## Current state in the target
- `<path:line>`: <what exists now that this touches or extends>
- `<field>`: <the `path:line` where the target already holds its data, or what the target must add to get it>, one line per new field

## Done when
- <checkable criterion, one per line, including the test or call that proves it>

## Out of scope
- <what the target must not change, including every other consumer of this contract>
````

Rules:
- Every `path:line` is confirmed by `explorer` in the target as it is now.
- The contract is complete: the target implements it without opening this repo, and this repo codes against it without opening the target.
- With no path: write no file. Reply with each handoff as its own fenced block tagged `markdown` and opened with four backticks, so the inner `ts` block survives the paste. Nothing else in the reply.
- With a folder: write each handoff to its own file there, `Handoff <target repo> <YYYY-MM-DD>.md`. With a path ending in `.md`: write every handoff to that file, in the order they must land, separated by a `---` line. Write the handoffs as they are, without the outer fence, then reply with each file's path and the target repos in it, nothing else.
- If a file to write already exists, ask before overwriting it.
- If the guard blocks the write, print the handoffs as with no path, and say: "Run `/add-dir <folder>` once per session, or add the folder to `permissions.additionalDirectories` in `~/.claude/settings.json`, to let me write there."
- After the handoffs, do not code against a contract until the user confirms it landed in its target.
