#!/usr/bin/env python3
"""
Reproducible, PII-free benchmark comparing traditional shell commands
(cat, sed, grep, inline python3) against the compiled MoonBit `mctx` binary.
Verifies exit codes and required output content on every scenario so token
savings never come from silently dropping needed information.
"""
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "_build/native/release/build/cmd/main/main.exe"
if not BIN.exists():
    BIN = ROOT / "_build/native/debug/build/cmd/main/main.exe"


def est_tokens(text: str) -> int:
    ascii_c = sum(1 for c in text if ord(c) < 128)
    non_ascii = len(text) - ascii_c
    return max(1, (ascii_c + 3) // 4 + (non_ascii * 2 + 2) // 3) if text else 0


def run_argv(argv: list[str], env: dict[str, str]) -> tuple[str, float]:
    t0 = time.perf_counter()
    p = subprocess.run(argv, cwd=ROOT, capture_output=True, text=True, env=env)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    if p.returncode != 0:
        raise RuntimeError(f"command failed ({p.returncode}): {argv}\nstderr: {p.stderr}")
    return p.stdout, dt_ms


def main() -> int:
    if not BIN.exists():
        print(f"mctx binary not found at {BIN}. Run: moon build --target native --release", file=sys.stderr)
        return 1

    clean_env = {k: v for k, v in os.environ.items() if k != "MCTX_STATE"}
    m = str(BIN)

    with tempfile.TemporaryDirectory(prefix="mctx-bench-") as tmpdir:
        state_file = str(Path(tmpdir) / "state.tsv")
        # Prime state with the EXACT SAME query as Scenario 2
        primed_out, _ = run_argv(
            [m, "md", "fixtures/runbook.md", "--section", "deployment", "--state", state_file],
            clean_env,
        )
        assert "deployctl rollback" in primed_out, "Primed section read missing child subsection!"

        scenarios = [
            (
                "1. Read Markdown section incl. subsections (Deployment)",
                ["cat", "fixtures/runbook.md"],
                "cat fixtures/runbook.md",
                [m, "md", "fixtures/runbook.md", "--section", "deployment"],
                "mctx md fixtures/runbook.md --section deployment",
                ["Canary Rollout", "deployctl rollback"],
            ),
            (
                "2. Re-read unchanged section (exact same query w/ state)",
                ["sed", "-n", "1,260p", "fixtures/runbook.md"],
                "sed -n '1,260p' fixtures/runbook.md",
                [m, "md", "fixtures/runbook.md", "--section", "deployment", "--state", state_file],
                "mctx md fixtures/runbook.md --section deployment --state $S",
                ["UNCHANGED fixtures/runbook.md"],
            ),
            (
                "3. Extract Markdown tables",
                ["cat", "fixtures/runbook.md"],
                "cat fixtures/runbook.md",
                [m, "md", "fixtures/runbook.md", "--tables"],
                "mctx md fixtures/runbook.md --tables",
                ["search-indexer\tMoonBit\t8083", "SEV-1\t5 min"],
            ),
            (
                "4. Filter TSV registry (inline Python vs mctx data)",
                [
                    "python3",
                    "-c",
                    "import csv; r=[x for x in csv.DictReader(open('fixtures/services.tsv'),delimiter='\\t') if x['language']=='rust']; print('\\n'.join(str(x) for x in r))",
                ],
                "python3 -c \"import csv; r=[x for x in csv.DictReader(open('fixtures/services.tsv'),delimiter='\\t') if x['language']=='rust']; print('\\n'.join(str(x) for x in r))\"",
                [m, "data", "fixtures/services.tsv", "--where", "language=rust", "--select", "service_id,tier,port,owner"],
                "mctx data fixtures/services.tsv --where language=rust --select service_id,tier,port,owner",
                ["auth-worker\tcore\t8081\tsecurity", "metrics-ingestor\tcore\t8091\tobservability"],
            ),
            (
                "5. Group-by error stats on JSONL (inline Python vs mctx)",
                [
                    "python3",
                    "-c",
                    "import json,collections; c=collections.Counter(json.loads(l)['service'] for l in open('fixtures/events.jsonl') if json.loads(l)['level']=='error'); print(dict(c))",
                ],
                "python3 -c \"import json,collections; c=collections.Counter(json.loads(l)['service'] for l in open('fixtures/events.jsonl') if json.loads(l)['level']=='error'); print(dict(c))\"",
                [m, "data", "fixtures/events.jsonl", "--where", "level=error", "--stats", "service"],
                "mctx data fixtures/events.jsonl --where level=error --stats service",
                ["2\tbilling-sync", "1\tauth-worker"],
            ),
            (
                "6. Inspect TOML config value (inline Python vs mctx)",
                [
                    "python3",
                    "-c",
                    "import tomllib,json; print(json.dumps(tomllib.load(open('fixtures/config.toml','rb')),indent=2))",
                ],
                "python3 -c \"import tomllib,json; print(json.dumps(tomllib.load(open('fixtures/config.toml','rb')),indent=2))\"",
                [m, "data", "fixtures/config.toml", "--get", "server.port"],
                "mctx data fixtures/config.toml --get server.port",
                ["8083"],
            ),
            (
                "7. Search repo with minified JS (grep vs mctx grep)",
                ["grep", "-rn", "fetchWithRetry", "fixtures/repo"],
                "grep -rn fetchWithRetry fixtures/repo",
                [m, "grep", "fetchWithRetry", "fixtures/repo"],
                "mctx grep fetchWithRetry fixtures/repo",
                ["app.ts", "fetchWithRetry"],
            ),
        ]

        print(f"{'Scenario':56s} | {'Cmd Tok':>13s} | {'Out Tok':>15s} | {'Out Saved':>9s} | {'Latency (ms)':>14s}")
        print("-" * 118)

        tot_b_cmd = tot_m_cmd = 0
        tot_b_out = tot_m_out = 0

        for name, base_argv, base_str, mctx_argv, mctx_str, expected_substrings in scenarios:
            b_out, b_ms = run_argv(base_argv, clean_env)
            m_out, m_ms = run_argv(mctx_argv, clean_env)

            for needle in expected_substrings:
                if needle not in m_out:
                    raise AssertionError(f"[{name}] expected {needle!r} in mctx output:\n{m_out}")

            bc = est_tokens(base_str)
            mc = est_tokens(mctx_str)
            bo = est_tokens(b_out)
            mo = est_tokens(m_out)

            tot_b_cmd += bc
            tot_m_cmd += mc
            tot_b_out += bo
            tot_m_out += mo

            saved_pct = (1.0 - mo / max(bo, 1)) * 100.0
            print(
                f"{name:56s} | {bc:4d} -> {mc:4d} | {bo:5d} -> {mo:5d} | {saved_pct:8.1f}% | {b_ms:5.1f} -> {m_ms:5.1f}"
            )

        print("-" * 118)
        cmd_sav = (1.0 - tot_m_cmd / max(tot_b_cmd, 1)) * 100.0
        out_sav = (1.0 - tot_m_out / max(tot_b_out, 1)) * 100.0
        print(
            f"{'TOTAL':56s} | {tot_b_cmd:4d} -> {tot_m_cmd:4d} | {tot_b_out:5d} -> {tot_m_out:5d} | {out_sav:8.1f}% | cmd_tok -{cmd_sav:.1f}%"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
