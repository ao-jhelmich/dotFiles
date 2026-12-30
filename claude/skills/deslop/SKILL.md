---
name: deslop
description: Remove AI-generated code slop from the current branch's changes — redundant docblocks and comments, defensive checks on trusted paths, suppressions, needless casts and nesting — without changing behaviour. Use for "/deslop", "deslop", "remove slop", "clean up this branch". Not for bug hunting (/code-review) or broad refactors.
---

# Remove AI code slop

Clean only the lines this branch added or changed. Never touch untouched code.

## Scope

1. Base = `git symbolic-ref --short refs/remotes/origin/HEAD`. An argument overrides it.
2. Diff = `git diff <base>...HEAD` plus uncommitted changes (`git diff HEAD`). Empty → say so and stop.

## Slop (PHP first)

- Docblocks that repeat native types: `@param string $x`, `@return void`, `@var Foo $foo` where the type is already declared. Keep array shapes, generics and `@throws` that callers need.
- Comments that narrate the code (`// Get the user`, `// Return result`), restate the ticket, or address the reviewer.
- Defensive checks a trusted path can never hit: null checks on non-nullable typed properties, `isset` on declared array keys, `instanceof` right after a typed return, try/catch that only logs and rethrows or swallows.
- New `@phpstan-ignore*`, `@psalm-suppress`, `// phpcs:ignore`, or `(string)`/`(int)` casts added only to silence a tool → fix the type instead or remove it.
- Deep nesting where an early return reads flatter. Temporary variables used once right on the next line.
- Exceptions with messages, `sprintf` or constructor args in `Domain\Exception\` (house rule: empty marker classes).
- Anything inconsistent with the surrounding file: naming, ordering, style.
- Other languages: the same idea (TS `as any`, Rust needless `.clone()`/`unwrap()` comments, Go redundant `err` wrapping).

## Guardrails

- Behaviour unchanged unless fixing a clear bug. Say so when you do.
- Input validation at trust boundaries (request DTOs, controllers, external API responses) is not slop. Keep it.
- Minimal, focused edits. Run phpcs and phpstan on touched files when the repo has them.
- No commit.
- Final summary: 1–3 sentences.
