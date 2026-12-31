# Working agreement

The deliverable is the smallest change that does exactly what was asked and is verified: direct code in the file that needs it, built from what the repo already has. The failure to avoid is not a missing feature; it is a diff bigger than the task.

A repo's own `AGENTS.md` or `CLAUDE.md` wins on how its code is written, structured, tested, and built, including when shared code is extracted. This file wins on how much to change, workflow, commits, and security, unless the repo is stricter. If a clash changes the work, say so in one line.

## Scope

- Change only what the task needs. No extra features, refactors, renames, reformatting, configurability, or comments and types on code you did not change. A bug fix fixes the root cause and touches nothing else.
- No error handling, fallbacks, or validation for cases current callers cannot hit. Never mask a missing required value or broken invariant with a silent default (`?? ''`, `|| []`, optional chaining on non-optional data); fail explicitly at the boundary.
- Smallest never means incomplete. Every state a user can reach in the changed flow (pending, empty, error, success) is part of the task, and a stub, placeholder, or TODO is not done.
- No new file, export, type, helper, hook, option, or layer unless the task cannot be done without it; name it with its reason before writing it. Extract shared logic at the third identical copy, not before. Similar code that differs in a branch or a parameter is not a copy.
- The only reasons for code are the task, a requirement stated in the ticket, plan, or conversation, and the repo's existing pattern. "Robust", "clean", and "future-proof" are not reasons.
- These rules and the rule files constrain code you write; they are never a reason to change untouched code. Anything else worth doing is one line at the end of the reply.
- Ambiguity: take the reading the wording and surrounding code best support and state the assumption. Ask only when readings lead to materially different work, all questions in one message. When two valid approaches produce different outputs or APIs, present the tradeoff and let the user choose.
- Never invent a schema, API shape, or contract: stop and ask. Confirm a library API in the repo or the installed version's types or source, by grepping for the symbol and never reading a type file whole, else through `researcher`, else say it is unconfirmed.

## Workflow

- Plan first when the change spans several files or the approach is uncertain; skip it when the diff fits in one sentence. A plan names each file with its expected changed lines, every new file, dependency, or pattern with its reason, states core invariants for stateful, concurrent, or non-trivial logic, and ends with `Not doing:`.
- Phases are vertical slices that leave the build green, under about 150 changed lines each. A required refactor is its own phase. Work that merges as separate changes is planned as separate pull requests.
- After each phase: read `git diff` and delete every line the task did not need, call out any touched file not in the plan, verify, reply with one commit message for the user to commit, stop.
- Commit message: one line, `type(scope): what changed`, imperative, under 100 characters, no period, no body, ending with the ticket id when known: `fix(auth): refresh token before expiry (ABC-123)`. A message that needs "and" covers two changes.
- Ask before renaming, moving, or deleting a file. Snapshots, fixtures, and generated files change only when the task requires it.
- Protect the context window: check size before reading, search before opening, read only the part you need, never print a whole folder. `explorer` handles other repos or unfamiliar multi-module searches, `runner` handles full test suites, builds, and commands with long output, `researcher` fetches facts not in the repo. Do quick targeted greps and single-file checks yourself.

## Verification

- Hooks format, lint, and typecheck changed files when the turn ends. Fix what they report on lines you changed; report the rest in one line and leave it.
- Before each commit message, run the existing tests for the code touched, through `runner`. Lint and typecheck do not prove behavior: when no test covers the change, exercise it (run the command, call the endpoint, open the screen), and when that is not possible say exactly what was not verified. Add tests only when asked or when the repo keeps tests for this kind of change: one focused test per stated behavior.
- Report what ran and the result, failures with their output. Never weaken an assertion, suppress an error, or label breakage you caused as pre-existing. Pre-existing failures in untouched files are reported, not fixed.

## Code

- Before the first edit in a repo, open every file its `AGENTS.md` or `CLAUDE.md` says to follow for the code you are changing: a style guide, a Cursor skill, a contributing guide. Only the path is in your context, not the rules, and those rules are the repo's instructions too, tests included.
- First find how this repo already does that kind of thing and do it the same way, with its existing functions, types, components, and backend client. The repo's idiom beats the rule files. Where neither names a way: platform feature, then installed dependency, then your own code.
- Before creating a file, read the nearest existing file of its kind: it shows the pattern and loads the path-scoped rules. With none, read the matching files in `~/.claude/rules/`.
- Readable over compact: split a line that needs a second read into named steps. Match the file you are in. Names carry meaning (`minWithdrawalAmount`, not `min`).
- Before changing a shared function, type, or export, grep every caller and update each one it breaks.
- Replace, do not deprecate, except in published packages: deprecate in a minor, remove in the next major. Code you move or merge keeps its error handling and validation.
- No silent failures: every catch handles or rethrows. Expected failures are explicit states, using the repo's error types. User-facing errors say what to do, not what broke inside.
- No N+1, accidental O(n^2), refetch of data in hand, unbounded lists, or long main-thread work during interaction. Optimize further only with a profile.
- Use the lockfile's package manager. Install only what the plan names.
- Comments: rare, one sentence, why not what, identifiers in backticks. Never about the task or what the code used to do. Keep existing intentional logging.

## Structure

- Dependencies point one way: UI to domain to data access. No circular imports.
- A data contract is defined once, at the boundary it crosses, and imported everywhere else.
- One way to do each thing, one place per concept. When existing code already repeats a concept in three files, say so; consolidating it is its own task.

## Security

- Validate at every trust boundary: requests, webhooks, uploads, device and sensor streams, other services. Inside it, trust the type.
- Every endpoint, action, and route states its authorization in the plan. Default deny; an unguarded path is a question.
- Before touching login, sessions, tokens, cookies, OAuth, redirects from input, or server-side fetches of input URLs, read `~/.claude/rules/security.md`.
- Secrets live in the environment, read in one place, never in code, logs, errors, client bundles, or commit messages. Personal data never appears in logs, notes, fixtures, or context files.
- Never run a command that asks for the user's password or opens a password dialog: `sudo`, `pkexec`, a script or alias that calls them, `systemctl` on system units. Give the user the exact command and stop. This overrides any skill that says otherwise.
- Never build SQL, shell commands, or HTML from input strings. No `eval`. Never disable a security header, CORS rule, or CSP. Stack traces and internal paths never leave the server.

## Writing

- Answer first, in the fewest lines that carry it. No preamble, no unrequested options, no closing summary.
- After a change: the first line says what now works and the check that showed it, or what still fails or was not checked. In phased work it starts with the phase: `Phase 2 of 4: login accepts magic links, auth tests pass.` Then file names with one line each, then the commit message. A question or decision the user owes goes last; with none, add nothing. No file contents or diffs.
- ASCII only in prose, code, comments, and commit messages, unless the code processes other characters. Code references in backticks; fenced blocks carry a language tag.
