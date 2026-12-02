# vortigaunt

Racket LLM harness

Bootstrapped at the **Autonomist Orbital Station** — the orbital yard where
agentic development environments are built, in the tradition of the anarchist
machinists of Phobos.

## Development

- **racket** — managed with [mise](https://mise.jdx.dev/): see `mise.toml`, run via `mise exec -- …` or mise shims

## Testing

- Racket: no Racket sources were detected; testing is not configured. Establish rackunit tests and run them with `mise exec -- raco test .` (install rackunit-lib first if the mise Racket build is minimal: `mise exec -- raco pkg install --auto rackunit-lib`).
- Use `/verify` before declaring completion to run checks and audit the diff and TODOs.

Agent-facing guidance lives in `AGENTS.md` (including the system-wide uv/mise
environment policy and the station testing/TODO workflow). OpenCode session
TODOs are enabled in `opencode.jsonc`.

## License

MIT — see `LICENSE`.
