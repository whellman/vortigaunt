# vortigaunt

A self-building Racket LLM harness, in the Symbolics Genera tradition.

Bootstrapped at the **Autonomist Orbital Station** — the orbital yard where
agentic development environments are built, in the tradition of the anarchist
machinists of Phobos.

## What it is

Vortigaunt is a Racket GUI coding-assistant shell: a chat window that talks to
an LLM, with tools. The experiment is not the chat — it is the trajectory.
Vortigaunt can evaluate Racket expressions inside its own process, save the
resulting program state to disk, and eventually read and edit its own source
under human review. The harness builds itself from the inside.

It starts ultraminimal: one entry file, a few small modules, four tools.

## Driving ethos

- **Ultraminimal core.** The smallest thing that works. Standard library
  first; every dependency must argue its way in. The entire bootstrap target
  is stdlib-only plus a single `raco pkg install` (`gui-lib`).
- **Self-hosting trajectory.** `~eval` evaluates Racket inside Vortigaunt's
  own process — not a sandbox impersonation of it. What the model changes, the
  harness actually becomes (after the gate, see below).
- **No hidden state.** Program state is inspectable, replayable text: chat
  history and every evaluated form persist as a plain session script, never an
  opaque serialized blob.
- **Human at the gate.** Self-modifications land through git, reviewed, before
  they become the program. The gate is the safety mechanism, not a sandbox.
- **One bit, no gloss.** Every pixel is on or off. No anti-aliasing, no
  gradients, no subpixel tricks. Grey is stipple; images are dithered;
  rendering is deterministic and unit-testable.

## Look & feel

The display is styled after a Symbolics Genera console:

- **Polarity: black-on-white.** White background, black text and ink, thick
  black borders — the classic Genera screenshot look.
- **Typeface: the real `CPTFONT`.** Genera's default screen font (Symbolics
  Genera Fix, Roman, 12px), recovered from the pinned `Genera-8-5.vlod` world
  and published as Unicode BDF by the
  [`htayj/genera-fonts`](https://github.com/htayj/genera-fonts) recovery
  project (v0.1.3). The BDFs are vendored under `assets/fonts/` and rendered by
  a pure-Racket BDF parser that blits one-bit glyph bitmaps directly — no
  system font install, no outline rasterizer, crisp by construction,
  testable headlessly.
- **Custom-drawn everything.** Transcript and command line are both drawn on
  our own canvas; no native widget theming leaks inside the frame. We own the
  caret and editing logic.
- **Grey is stipple.** Inactive or secondary regions use Genera-style checkered
  stipple patterns, not computed greys.
- **Images are dithered.** Anything fetched or rendered pictorially goes
  through Bayer 8×8 ordered dithering to 1-bit before it reaches the screen.

### Font provenance and legal basis, stated plainly

The glyph bitmaps are third-party recovery artifacts pinned by checksum in
`assets/fonts/`; we never regenerate or hand-edit them. The upstream tooling is
BSD-3-Clause. The historical glyph shapes are published on the U.S.
"typeface as typeface" basis (37 C.F.R. § 202.1(e); Compendium § 313.3(D)) as
directed by that project's `NOTICE.md` — this is **not** a license grant from
Symbolics, and that notice takes no position on non-U.S. law. We carry the
notice and provenance unmodified alongside the assets and say what we rely on
rather than implying more.

## Roadmap

- [x] **Phase 0 — Charter.** This document.
- [ ] **Phase 1 — Bootstrap console.** Entry `main.rkt` plus a small
      `vortigaunt/` collection: frame + custom canvas transcript and command
      line in CPTFONT, monochrome theme from the first pixel, BDF parser +
      glyph blitter, Bayer ditherer, OpenAI-compatible chat completions over
      `net/url` (endpoint/key/model via env vars), tool-call loop scaffold.
- [ ] **Phase 2 — Initial tools.** `~webfetch` (raw GET), `~websearch`
      (DuckDuckGo HTML scrape — honest label: brittle, replaceable, chosen
      because it needs no key), `~eval` (live in-process namespace under a
      dedicated custodian, definitions tracked), `~save` (replayable session
      script: chat history + evaluated forms, replayed on startup). Fetched
      images displayed through the dither pipeline.
- [ ] **Phase 3 — Self-building.** Vortigaunt introspects its own source,
      proposes edits, and lands them through the human git gate; it grows its
      own toolset the same way.

## Bootstrap plan

Prerequisites:

```sh
mise install                                          # Racket toolchain from mise.toml
mise exec -- raco pkg install --auto gui-lib          # one-time; provides racket/gui/base and racket/draw
```

(The mise Racket build is minimal; `rackunit` and `net/url` are already
present, the GUI layer is not, and this single package adds it.)

Build order (Phase 1):

1. `assets/fonts/` — vendored CPTFONT BDFs + upstream NOTICE, checksum-pinned.
2. BDF parser and glyph blitter (pure `racket/draw`, headless-testable).
3. Bayer ditherer (same constraints).
4. Monochrome theme + frame + transcript canvas + command-line canvas.
5. Chat completions client (`net/url`, JSON) with env-var config.
6. Tool-call loop wiring the four Phase 2 tool stubs.
7. Session save/replay (`~save` as a plain `.rkt`/`.rktd` script).

Configuration is environment-first: base URL, API key, and model name come
from env vars; there is no config file until one earns its existence.

## Development

- **racket** — managed with [mise](https://mise.jdx.dev/): see `mise.toml`, run via `mise exec -- …` or mise shims
- **gui-lib** — one-time install (above); supplies `racket/gui/base` and `racket/draw`
- Run: `mise exec -- racket main.rkt` (lands with Phase 1)

## Testing

- Tests live in `(module+ test)` submodules; runnable with
  `mise exec -- raco test .` (installs `rackunit-lib` first if the mise build
  is minimal: `mise exec -- raco pkg install --auto rackunit-lib`).
- Headless safety: requiring any module must never open a window. GUI entry
  points live in `(module+ main)`; font and dither tests render to
  `racket/draw` bitmaps only.
- Use `/verify` before declaring completion to run checks and audit the diff
  and TODOs.

Agent-facing guidance lives in `AGENTS.md` (including the system-wide uv/mise
environment policy and the station testing/TODO workflow). OpenCode session
TODOs are enabled in `opencode.jsonc`.

## License

MIT — see `LICENSE`. Vendored font assets carry their own upstream
license/notice, described above and preserved unmodified in `assets/fonts/`.
