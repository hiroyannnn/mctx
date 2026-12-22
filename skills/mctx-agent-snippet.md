# Compact AGENTS.md / Skill Snippet (~85 tokens)

Paste the block below into `AGENTS.md` (or a skill) so coding agents save tokens without adding prompt bloat:

```markdown
## Token-efficient reads (`mctx`)
Prefer `mctx` over raw `cat`/`sed`/`rg`/inline `python3` when inspecting docs, structured data, or searching:
- Docs/Markdown: `mctx md <file> --section <topic>` (returns section + subsections + outline; or `--outline`, `--tables`, `--tasks`)
- Repeat reads: set `MCTX_STATE="$HOME/.cache/mctx-state.tsv"` so unchanged queries return 1-line `UNCHANGED` (`--force` to bypass)
- JSON/JSONL/TSV/CSV/TOML: `mctx data <file> --schema` or `--where k=v --select a,b --stats col`
- Search/Slice: `mctx grep "a|b" [dir]` / `mctx slice <file> 1:80,140:200` (auto-clipped & budgeted)
```
