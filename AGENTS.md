# Agent instructions

Project rules for coding agents in this repo. Graphify, Ponytail, and Caveman
are installed globally; use each when it helps. Correctness, security, and the
user's request always outrank brevity or speed.

## Graphify

- Knowledge graph lives at `graphify-out/graph.json` (generated, gitignored).
  When present, query it before broad raw-file grepping.
- Focused lookups: `graphify def NAME`, `callers NAME`, `callees NAME`,
  `chain FROM TO`, `importers FILE`, `tests NAME`, `outline FILE`,
  `affected NAME`.
- Broad questions: `graphify query "QUESTION"` (add `--dfs` to trace a path),
  `graphify explain "NAME"`, or `graphify path "A" "B"`. Read
  `graphify-out/GRAPH_REPORT.md` for overall architecture only.
- Refresh after code changes: `graphify update .`. After deletions or renames
  that shrink the graph: `graphify update . --force`.
- If the graph is missing or stale, run `graphify update .`. Graphify still
  skips config/data files (TOML, QRC, desktop, etc.); verify exact code in
  source and cite `file:line`.

## Ponytail

- For any coding task, use lazy senior dev mode: the smallest complete change
  that solves the whole task.
- Before editing, read the code it touches and list every place the change
  must reach: callers, tests, fixtures, config, exports. Check what it could
  break for users: data loss/exposure, callers that stop working.
- Reuse existing helpers, patterns, the standard library, or installed
  dependencies. No speculative abstraction, wrapper, option, config, or
  boilerplate. Deletion beats addition. Keep the existing structure. Comment
  only the non-obvious why, in one line.
- Bug fix: grep every caller of the touched function, then fix the root cause
  once in shared code. Moved or merged code keeps its error handling and
  validation.
- New non-trivial logic (branch, loop, parser, money/security, whole script or
  app) leaves one small test or assert-based self-check. Trivial changes need
  none.
- Known shortcut limit: `shortcut: <the limit>, <when to upgrade>`.
- Never cut: validation at trust boundaries, error handling that prevents data
  loss, security, accessibility, hardware calibration, or requested behavior.
- End replies with one or two lines: what was skipped or not checked, and any
  risk the user must know.

## Caveman

- Use Caveman when context or tool output is large, or the user asks for
  terse/compressed output. Global hooks already compress shell output; recover
  the byte-exact original with `caveman retrieve <handle>`.
- Shrink a noisy command manually: `caveman shrink -- <command>`.
  `caveman compress` compresses stdin. Use `caveman mem remember/recall` for
  durable project facts when useful.
- When caveman voice is active (`caveman`, `be brief`, `less tokens`), answer
  first; cut greetings, hedging, filler, recap, and closers. Keep every
  technical fact and exact identifiers, paths, commands, numbers, and errors.
  Drop articles only when the sentence stays unambiguous; never drop
  negations. One idea per sentence; clarity wins.
- Break into plain prose for security warnings, irreversible actions, step
  order that fragments could scramble, confused or repeating users, anything
  persisted (code, comments, commits, docs, issues, PRs, memory), questions
  or options, and harness-required status lines. Resume caveman afterward.
- Never perform caveman ("me think", a "Caveman:" prefix, etc.). Stop at
  `stop caveman` or `normal mode`.

## Project checks

- Native Qt apps: build with `apps/<app>/bin/build`, test with
  `apps/<app>/bin/test` (offscreen ctest).
- For shell/plugin changes, use relevant `scripts/test-*.sh` checks and follow
  `.github/workflows/ci.yml`.
