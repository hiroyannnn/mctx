# mctx

**Token-budgeted, single-shot CLI reader for coding agents — written in MoonBit.**

`mctx` replaces repetitive, high-bloat shell patterns (`cat`, `sed -n`, `rg`/`grep`, and inline `python3 -c` / `jq` one-liners) with a single zero-dependency native binary (~5 ms startup) designed specifically to minimize LLM context consumption without adding extra agent round-trips.

> 日本語サマリ：コーディングエージェント（Codex / Claude Code 等）が繰り返し実行する Markdown 読込・JSON/JSONL/TSV/CSV/TOML 集計・検索・ファイル抜粋を、**単一ネイティブバイナリ（依存ゼロ・起動約5ms）**にまとめ、出力トークン・コンテキスト再送トークン・compaction 後の再読込を削減するための MoonBit 製 CLI です。

---

## Why `mctx`?

Empirical profiling of long-running coding-agent sessions reveals four major local shell token sinks:

1. **Full-document Markdown / skill dumps** (`cat` / `sed -n '1,260p'`) when only one section, table, or checklist is needed.
2. **Repeated reads of unchanged files** within the same session (especially right after context compaction).
3. **Verbose inline Python one-liners** (`python3 - <<'PY' ...`) just to filter TSV/CSV, inspect TOML, or group-by JSONL — burning expensive *output tokens* to generate boilerplate scripts.
4. **Unbounded `grep` / `cat` output** on minified JS bundles, lockfiles, or huge JSON blobs.

### Design Principles (so it actually saves tokens)

- **Single-shot extraction (no extra round-trips):** `mctx md file.md --section deploy` returns the matched section body *plus* a compact outline of all remaining sections in **1 call** — avoiding the trap where exploratory turns re-send the entire prompt cache.
- **Automatic `UNCHANGED` skip (query-aware):** Set `MCTX_STATE="$HOME/.cache/mctx-state.tsv"` (or pass `--state` / `--if-changed <sha256>`) so repeating the same query on an unchanged file returns a 1-line `UNCHANGED` digest (~18 tokens) instead of dumping the whole file again. Different queries on the same file never collide, state files are validated with a `# mctx-state-v1` header and written atomically (`0600`, refusing symlinks), and `--force` bypasses the cache anytime.
- **Compact TSV by default:** Structured queries emit tab-separated values rather than pretty-printed JSON (~40–68% fewer tokens).
- **Hard line-clipping & token budgets:** Every command respects `--max-tokens` (default `1200`) and `--max-line` (default `240`, `160` for `grep`) so minified lines never blow up context.
- **CLI over MCP:** Adding a 6-line `AGENTS.md` / skill snippet costs ~85 tokens once, versus hundreds/thousands of tokens per turn for MCP tool schemas.

---

## Installation

Requires [MoonBit](https://www.moonbitlang.com/download/) (`moon`).

```sh
git clone https://github.com/hiroyannnn/mctx.git
cd mctx
./install.sh
```

Or build manually:

```sh
moon build --target native --release
cp _build/native/release/build/cmd/main/main.exe ~/.local/bin/mctx
```

---

## Usage

### Smart Auto-Dispatch

```sh
# Routes by extension: .md -> md, .json/.jsonl/.tsv/.csv/.toml -> data, else -> slice
mctx README.md --section install
mctx data.jsonl --schema
mctx src/app.ts 1:60
```

### 1. Markdown & Docs (`mctx md`)

```sh
mctx md runbook.md --outline                     # Heading tree with line ranges & token estimates
mctx md runbook.md --section deployment          # Matched section + outline of other sections (1 call)
mctx md runbook.md --match "rollback"            # Sections whose title or body match query
mctx md runbook.md --tables                      # Extract Markdown tables as compact TSV
mctx md runbook.md --tasks                       # Extract - [ ] / - [x] checklists
mctx md runbook.md --frontmatter                 # Extract YAML frontmatter
mctx md runbook.md --links                       # Extract [label](url) links as TSV
mctx md a.md b.md --state "$HOME/.cache/mctx-state.tsv" # Skip unchanged queries on repeat reads
```

### 2. Structured Data (`mctx data`)

Supports **JSON**, **JSONL / NDJSON**, **TSV**, **CSV** (RFC-4180), and **TOML** with zero runtime dependencies.

```sh
mctx data events.jsonl --schema
mctx data services.tsv --where language=rust --select service_id,tier,port,owner
mctx data events.jsonl --where level=error --stats service
mctx data events.jsonl --where meta.env=prod --tail 10
mctx data config.toml --get server.port
```

`--where` supports exact match (`k=v`), inequality (`k!=v`), case-insensitive Unicode substring (`k~sub`), nested dot-paths (`meta.env=prod`), and multiple `--where` flags (AND).

### 3. Budgeted Search & File Slicing (`mctx grep`, `mctx slice`, `mctx hash`)

```sh
# File-grouped, line-clipped recursive search (skips .git, node_modules, _build, lockfiles, *.min.js, binaries)
mctx grep "fetchWithRetry|timeout" src/ -i --ext .ts,.mbt --max-per-file 8

# Multi-range line slicing with line numbers and line-clipping
mctx slice src/app.ts 1:40,120:160 --max-tokens 800

# Content SHA-256 prefix + line/token stats
mctx hash README.md config.toml
```

---

## Agent Integration (`AGENTS.md`)

**Important empirical finding:** Put a compact 4-line hint inline in `AGENTS.md` rather than registering a separate `SKILL.md` file. In live coding-agent A/B tests on a 6-question repo inspection benchmark:

| Setup | Accuracy | Tool Turns | Total Tokens | vs Baseline |
|---|---:|---:|---:|---:|
| Baseline (`cat`/`sed`/`grep`/`python3`) | 5/6 (false H2 inside code fence) | 2 | 109,485 | — |
| `mctx` via separate `SKILL.md` | 6/6 | 3 (+1 turn reading `SKILL.md`) | 153,565 | +40.3% (overhead) |
| **`mctx` via 4-line `AGENTS.md` inline hint** | **6/6** | **1** | **75,988** | **-30.6%** |

Paste this compact block (~75 tokens) into `AGENTS.md`:

```markdown
- If `mctx` is on PATH, prefer it over raw `cat`/`sed`/`rg`/inline `python3` and batch into 1 call whenever possible (no separate skill doc needed):
  - Markdown: `mctx md <file> --section "A,B"` / `--outline` / `--tables` / `--tasks`
  - Data (JSON/JSONL/TSV/CSV/TOML): `mctx data <file> --schema` / `--where k=v --select a,b` / `--stats col` / `--get a.b`
  - Search/Slice/Repeat reads: `mctx grep "a|b" [dir]` / `mctx slice <file> 1:80,140:200` (use `--state "$HOME/.cache/mctx-state.tsv"` or `MCTX_STATE`; `--force` to bypass)
```

---

## Benchmark (Reproducible, PII-free Synthetic Fixtures)

Run locally with:

```sh
moon build --target native --release
python3 bench/benchmark.py
```

Measured on Apple Silicon (native release build):

| Scenario | Cmd Tokens (Base → `mctx`) | Output Tokens (Base → `mctx`) | Output Saved | Latency (ms) |
|---|---:|---:|---:|---:|
| 1. Read Markdown section incl. subsections (`cat` vs `--section`) | 6 → 12 | 941 → 349 | **-62.9%** | 3.8 → 3.4 |
| 2. Re-read unchanged section (`sed` vs exact query + `--state`) | 9 → 15 | 941 → 18 | **-98.1%** | 2.8 → 3.6 |
| 3. Extract Markdown tables (`cat` vs `--tables`) | 6 → 9 | 941 → 128 | **-86.4%** | 3.3 → 3.4 |
| 4. Filter TSV registry (inline `python3` vs `mctx data`) | 41 → 23 | 156 → 63 | **-59.6%** | 36.4 → 3.7 |
| 5. JSONL error group-by (inline `python3` vs `mctx data --stats`) | 44 → 17 | 15 → 44 | -193.3%* | 22.9 → 3.1 |
| 6. Inspect TOML key (inline `python3` vs `mctx data --get`) | 28 → 12 | 154 → 20 | **-87.0%** | 28.1 → 3.3 |
| 7. Repo search with minified JS (`grep -rn` vs `mctx grep`) | 10 → 10 | 77 → 37 | **-51.9%** | 3.6 → 2.7 |
| **TOTAL** | **144 → 98 (-31.9%)** | **3,225 → 659** | **-79.6%** | — |

*\*Scenario 5 prints a structured header + frequency table (44 tok vs 15 tok raw dict), while still saving 27 expensive agent output tokens on command generation and running 4× faster.*

---

## Development

```sh
moon test --target native
moon fmt --check
moon info
```

## License

Apache-2.0
