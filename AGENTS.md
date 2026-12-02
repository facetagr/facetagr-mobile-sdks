# General Working Instructions

## Repository self-containment

- Treat this repository as the canonical, self-contained working set for the project.
- Keep project-relevant source, documentation, scripts, fixtures, reports, and reproducible outputs inside the repository.
- Do not leave essential context only in chat, temporary directories, another repository, or an external service. Add an in-repository link or summary when external references are needed.
- Temporary build products and caches may remain outside the repository, but move reusable results into the repository before completing work.
- Never copy credentials, secrets, private keys, or machine-specific caches into the repository. Record safe setup instructions or variable names instead.
- Preserve and extend repository documentation rather than overwriting existing instructions.

## Decision and learning history

- Read `docs/history/README.md` and the newest relevant entry before changing architecture or behavior, when those files exist.
- Record material decisions, reversals, discoveries, failed approaches, and verification evidence in `docs/history/` during the same session.
- Use one sortable file per session: `YYYY-MM-DD_HHMMSS_TZ.md`. Append to an existing session file; never rewrite older entries.
- Keep entries terse and link to canonical files instead of duplicating specifications or code.

## Session close-out

When asked to close out a session:

1. Append dated entries to relevant repository docs for decisions, reviews, narrative, and branch/code state.
2. Add persistent memory only for useful facts not already captured in repository docs or Git.
3. Audit reusable technical learning for a skill update; report `skill delta: none` when none is warranted.
4. End with a short, copy-ready resume prompt stating current status and the next concrete step.
