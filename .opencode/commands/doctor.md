---
description: Check station environment and agent-workflow compliance
---

Run `station doctor .` and fix any reported violations (e.g. `requirements.txt`
or a stray `Pipfile`, missing `uv.lock`, missing `mise.toml` for a non-Python
stack, stale policy/workflow blocks in `AGENTS.md`, disabled session TODOs, or
missing/stale station-owned `.opencode` agents and commands). Refresh the
station-owned files with `station adopt .`; do not change project semantics.
