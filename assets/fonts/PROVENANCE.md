# Font provenance

These are third-party recovery artifacts. **Never regenerate or hand-edit
them**; replace them only by re-vendoring from a new pinned upstream release
and re-pinning the checksums here.

## Source

- Project: [htayj/genera-fonts](https://github.com/htayj/genera-fonts)
  ("Reproducible Symbolics Genera 8.5 bitmap font recovery and Unicode release
  pipeline")
- Release: **v0.1.3** (2026-10-09)
- Artifact: `Genera-fonts-latin-v0.1.3.tar.gz`
- Archive SHA-256: `7001f82bf03943d61cc1481b07e48bb8c6d1ffd00880cd5657c8646814c2ae67`
- Upstream SHA-256 for the archive, as published alongside the release:
  `7001f82bf03943d61cc1481b07e48bb8c6d1ffd00880cd5657c8646814c2ae67`
- Glyph shapes recovered from the pinned `Genera-8-5.vlod`
  (SHA-256 `a8ee5e86cc7e322f7385af3e0cd579d7650d4dcfc3ce328acbf8b25515dd0672`,
  per upstream `config/font-identities.json`).

## Vendored files (SHA-256)

```
ff5b4af62b85ba7cb631ee880d4d421fce861ae5568a6c762e8fed5083acf7d7  cptfontb.bdf
8b0452132adc02d64acef8c588ad680a15daa457ad86444d314ebc5b66e56fae  cptfont.bdf
272f76c0b5134ffbef33b6840a382f4ec9c205e52e6c8802b5a5a65ff3fd327e  cptfonti.bdf
0a705c7dcfd418784266bcb0357b8ac8d74d6884bd824b9fc96126dd786c8c52  hl12b.bdf
27c78ad79c249815424fe51c36f659a581f0fbc16d1e3e6d4d0dd46241b084ec  hl12.bdf
0a2775bbb90086ca112cfb6feeb9b512562139661427c58cf744e1e9e93d6503  NOTICE.md
4c7889c6052e2a8fafa780bf0d08152818032c1fab5a73317a2c7cc601517b7e  LICENSE
```

## What each font is

Per upstream's reviewed logical font identities (`config/font-identities.json`):

| File | Genera object | Logical family | Role in Vortigaunt |
|---|---|---|---|
| `cptfont.bdf` | `CPTFONT` | Fix, Roman, NORMAL | Body text, assistant messages |
| `cptfontb.bdf` | `CPTFONTB` | Fix, Bold-Extended, NORMAL | User messages |
| `cptfonti.bdf` | `CPTFONTI` | Fix, Italic, NORMAL | Tool I/O |
| `hl12.bdf` | `HL12` | Swiss, Roman, NORMAL | Status line |
| `hl12b.bdf` | `HL12B` | Swiss, Bold, NORMAL | System banners |

All are Unicode (`ISO10646-1`) BDF derivatives of one-bit Genera raster fonts;
no outlines, no synthesized scaling.

## Legal basis

`NOTICE.md` and `LICENSE` are copied unmodified from the upstream release. In
summary (the unmodified files are authoritative):

- Upstream tooling and documentation: BSD-3-Clause (`LICENSE`).
- The historical glyph shapes are published on the U.S. "typeface as typeface"
  basis (37 C.F.R. § 202.1(e); Compendium § 313.3(D)) as directed by upstream's
  `NOTICE.md`. This is **not** a license grant from Symbolics, and upstream's
  notice takes no position on non-U.S. law.
- Vortigaunt (MIT-licensed) does not relicense these assets; it distributes
  them alongside this provenance record, relying on the upstream publication
  basis as described above.

Verify integrity after any re-vendoring:

```sh
cd assets/fonts && sha256sum -c <<'EOF'
ff5b4af62b85ba7cb631ee880d4d421fce861ae5568a6c762e8fed5083acf7d7  cptfontb.bdf
8b0452132adc02d64acef8c588ad680a15daa457ad86444d314ebc5b66e56fae  cptfont.bdf
272f76c0b5134ffbef33b6840a382f4ec9c205e52e6c8802b5a5a65ff3fd327e  cptfonti.bdf
0a705c7dcfd418784266bcb0357b8ac8d74d6884bd824b9fc96126dd786c8c52  hl12b.bdf
27c78ad79c249815424fe51c36f659a581f0fbc16d1e3e6d4d0dd46241b084ec  hl12.bdf
0a2775bbb90086ca112cfb6feeb9b512562139661427c58cf744e1e9e93d6503  NOTICE.md
4c7889c6052e2a8fafa780bf0d08152818032c1fab5a73317a2c7cc601517b7e  LICENSE
EOF
```
