# vortigaunt

Racket LLM harness

## Commands

- `mise install` — install the Racket toolchain declared in `mise.toml`
- `mise exec -- racket <file.rkt>` — run a Racket program
- `mise exec -- racket main.rkt` — run Vortigaunt (lands with Phase 1; opens
  the GUI, never run it from tests or CI)
- `mise exec -- raco test <file-or-dir>` — run rackunit tests (`raco test .` covers the tree)
- `mise exec -- raco pkg install --auto <pkg>` — install a package
  (e.g. `rackunit-lib` or `gui-lib`, needed first if the mise Racket build is
  minimal; `gui-lib` supplies `racket/gui/base` and `racket/draw` and is the
  only runtime dependency beyond stdlib)
- `station doctor .` — check environment-policy and agent-workflow compliance

## Testing

- Tests live in `(module+ test)` submodules; run with `mise exec -- raco test .`
  (install `rackunit-lib` first if the mise Racket build is minimal:
  `mise exec -- raco pkg install --auto rackunit-lib`).
- Headless safety: requiring any module must never open a window. GUI entry
  points live in `(module+ main)`; font and dither tests render to
  `racket/draw` bitmaps only.
- Use `/verify` before declaring completion to run checks and audit the diff and TODOs.

## Conventions

- Read this file before working; keep it updated as the project evolves.
- The station policy and agent-workflow blocks are managed by `station` — do
  not edit them by hand; run `station policy sync .` to refresh them.
- The `.opencode` agents and commands are station-owned; run
  `station adopt .` to write or refresh them.
- Keep the testing commands above current as the project's tooling evolves.
- `assets/fonts/` holds pinned third-party font recovery artifacts (see
  README "Font provenance"): never regenerate or hand-edit them; provenance
  and licensing live in the NOTICE preserved alongside the assets.
- Roadmap phases are tracked in `README.md`; keep phase status current when
  work lands.

<!-- autonomist-workflow:begin -->
## Agent workflow

### Testing and completion

- Add behavior tests for features and regression tests for bug fixes.
- Run focused tests while working and the relevant full suite before declaring
  completion. Keep test-only dependencies out of runtime dependencies and
  commit lockfiles.
- Keep tests deterministic and isolated from machine state. Identify tests that
  require external services separately from self-contained tests.
- Never weaken, delete, skip, or rewrite existing tests merely to make a change
  pass. If a test is incorrect, explain why before changing it.
- If no test suite exists, establish the stack's conventional runner as part of
  the first functional change and document the exact command in `AGENTS.md`.
- Report the exact checks run and their outcomes. Explicitly disclose checks
  that were not run. Failed or unrun required checks mean work is not complete.

### TODO lifecycle

- Use `todowrite` for non-trivial, multi-step work; avoid ceremony for trivial
  changes. Give every item a specific, verifiable completion criterion.
- Keep at most one TODO in progress during sequential work. Mark an item in
  progress when starting it and completed immediately after its criterion is
  satisfied; do not batch status updates at the end.
- Never mark an item completed when it is partial or blocked, or when required
  checks fail or were not run. Do not delete unfinished items to look done.
- Revise an item when scope changes so its status remains truthful. Verify and
  integrate subagent results before completing the corresponding parent item.
- Before the final response, audit every TODO. Summarize genuinely unfinished
  work rather than forcing every item to completed.
<!-- autonomist-workflow:end -->

## Environment policy

<!-- autonomist-policy:begin -->
## Development environment policy (Autonomist Orbital Station)

System-wide rules, in effect for every project on this machine. They are also
enforced by opencode `policies` (hard denies, not overridable by projects).

- **Python is always managed with uv.** Use `uv run`, `uv add`, `uv sync`,
  `uv lock`, `uv venv`. Declare dependencies in `pyproject.toml` and commit
  `uv.lock`. Never use pip, pip3, pipx, poetry, conda, or easy_install.
  Python itself comes from uv (`uv python install`), never from system
  packages.
- **Everything else uses mise.** Declare non-Python tools in `mise.toml` under
  `[tools]`, install with `mise install`, and invoke via the mise shims on
  PATH or explicitly with `mise exec -- <cmd>`. Never call npm, npx, yarn,
  pnpm, bun, bunx, racket, or raco directly — use `mise exec -- npm ...`
  style invocations.
- **Do not fight the denies.** If these rules block a command, the fix is the
  project's `mise.toml` or `pyproject.toml`, not a bypass.
<!-- autonomist-policy:end -->
