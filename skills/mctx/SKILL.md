---
name: mctx
description: Token-budgeted, single-shot CLI reader for Markdown, JSON/JSONL/TSV/CSV/TOML, grep, and file slicing. Use instead of raw cat/sed/rg/inline python3 to cut context bloat.
---

# `mctx` Quick Reference

Prefer `mctx` over raw `cat` / `sed -n` / `rg` / inline `python3` when inspecting docs, structured data, or searching:

- Auto-dispatch: `mctx <file>` (`.md` -> structured reader, `.json/.jsonl/.tsv/.csv/.toml` -> schema/TSV, else -> budgeted slice)
- Markdown: `mctx md <file> --section <topic>` (returns matched section + subsections + outline of other sections in 1 call), `--outline`, `--tables`, `--tasks`, `--frontmatter`
- Data: `mctx data <file> --schema` | `--where k=v --select a,b` | `--stats col` | `--get a.b.0` | `--tail 20`
- Search/Slice: `mctx grep "a|b" [paths...]` (file-grouped, line-clipped) | `mctx slice <file> 1:80,140:200`
- Skip unchanged re-reads: set `MCTX_STATE="$HOME/.cache/mctx-state.tsv"` or pass `--state <file>` (query-aware; bypass with `--force`)
