///|
test "run_cli version and help" {
  let (c1, out1) = @mctx.run_cli(["version"])
  assert_eq(c1, 0)
  assert_true(out1.contains("mctx 0.1.0"))

  let (c2, out2) = @mctx.run_cli(["help"])
  assert_eq(c2, 0)
  assert_true(out2.contains("mctx md"))
  assert_true(out2.contains("mctx data"))
}

///|
test "run_cli md section and state unchanged skip" {
  let state_path = "/tmp/mctx_int_test_state.tsv"
  let doc_path = "/tmp/mctx_int_test_doc.md"
  let content = "# Intro\nHello\n## Deploy\nRun deployctl\n## Logs\nInspect logs\n"
  assert_true(@sysfs.write_string_to_file(doc_path, content))
  // Reset state
  assert_true(@sysfs.write_string_to_file(state_path, ""))

  let (c1, out1) = @mctx.run_cli([
    "md", doc_path, "--section", "deploy", "--state", state_path,
  ])
  assert_eq(c1, 0)
  assert_true(out1.contains("Run deployctl"))
  assert_true(out1.contains("OTHER SECTIONS (outline)"))

  let (c2, out2) = @mctx.run_cli([
    "md", doc_path, "--section", "deploy", "--state", state_path,
  ])
  assert_eq(c2, 0)
  assert_true(out2.has_prefix("UNCHANGED "))

  // Different query on the same file MUST NOT return UNCHANGED
  let (c_diff, out_diff) = @mctx.run_cli([
    "md", doc_path, "--section", "logs", "--state", state_path,
  ])
  assert_eq(c_diff, 0)
  assert_true(!out_diff.has_prefix("UNCHANGED "))
  assert_true(out_diff.contains("Inspect logs"))

  // --force bypasses UNCHANGED
  let (c3, out3) = @mctx.run_cli([
    "md", doc_path, "--section", "deploy", "--state", state_path, "--force",
  ])
  assert_eq(c3, 0)
  assert_true(out3.contains("Run deployctl"))
}

///|
test "run_cli refuses to clobber non-state files and validates arguments" {
  let precious = "/tmp/mctx_not_a_state_file.txt"
  assert_true(@sysfs.write_string_to_file(precious, "important user data\n"))
  let doc_path = "/tmp/mctx_int_test_doc.md"
  let (c1, _) = @mctx.run_cli(["md", doc_path, "--outline", "--state", precious])
  assert_eq(c1, 0)
  // Original file must remain intact
  assert_eq(@sysfs.read_file_to_string(precious), Some("important user data\n"))

  // Missing flag values and invalid args return exit code 2
  let (e1, _) = @mctx.run_cli(["md", doc_path, "--section"])
  assert_eq(e1, 2)
  let (e2, _) = @mctx.run_cli(["data", doc_path, "--max-tokens", "abc"])
  assert_eq(e2, 2)
  let (e3, _) = @mctx.run_cli(["slice", doc_path, "bad:range"])
  assert_eq(e3, 2)
  let (e4, _) = @mctx.run_cli(["grep", "foo", "/tmp/nonexistent_mctx_path_xyz"])
  assert_eq(e4, 1)

  // read with leading value flag still dispatches by file extension
  let (c_read, out_read) = @mctx.run_cli([
    "read", "-t", "500", doc_path, "--outline",
  ])
  assert_eq(c_read, 0)
  assert_true(out_read.contains("# MD "))
}

///|
test "run_cli auto-dispatch via direct file path and read subcommand" {
  let doc_path = "/tmp/mctx_auto_dispatch.md"
  assert_true(@sysfs.write_string_to_file(doc_path, "# Title\nBody\n"))
  let (c1, out1) = @mctx.run_cli([doc_path, "--outline"])
  assert_eq(c1, 0)
  assert_true(out1.contains("# MD "))
  assert_true(out1.contains("Title"))

  let tsv_path = "/tmp/mctx_auto_dispatch.tsv"
  assert_true(@sysfs.write_string_to_file(tsv_path, "k\tv\na\t1\n"))
  let (c2, out2) = @mctx.run_cli(["read", tsv_path, "--schema"])
  assert_eq(c2, 0)
  assert_true(out2.contains("# DATA "))
}

///|
test "run_cli data tsv filter and jsonl stats" {
  let tsv_path = "/tmp/mctx_int_test_services.tsv"
  assert_true(
    @sysfs.write_string_to_file(
      tsv_path, "id\tlang\tport\napi\tgo\t8080\nidx\tmoonbit\t8083\n",
    ),
  )
  let (c1, out1) = @mctx.run_cli([
    "data", tsv_path, "--where", "lang=moonbit", "--select", "id,port",
  ])
  assert_eq(c1, 0)
  assert_true(out1.contains("idx\t8083"))
  assert_true(!out1.contains("api\t8080"))

  let jsonl_path = "/tmp/mctx_int_test_events.jsonl"
  assert_true(
    @sysfs.write_string_to_file(
      jsonl_path, "{\"svc\":\"a\",\"lvl\":\"err\"}\n{\"svc\":\"b\",\"lvl\":\"ok\"}\n{\"svc\":\"a\",\"lvl\":\"err\"}\n",
    ),
  )
  let (c2, out2) = @mctx.run_cli([
    "data", jsonl_path, "--where", "lvl=err", "--stats", "svc",
  ])
  assert_eq(c2, 0)
  assert_true(out2.contains("2\ta"))
}

///|
test "run_cli hash and unknown subcommand" {
  let p = "/tmp/mctx_int_test_hash.txt"
  assert_true(@sysfs.write_string_to_file(p, "abc"))
  let (c1, out1) = @mctx.run_cli(["hash", p])
  assert_eq(c1, 0)
  assert_true(out1.contains("ba7816bf8f01"))

  let (c2, out2) = @mctx.run_cli(["bogus"])
  assert_eq(c2, 2)
  assert_true(out2.contains("unknown subcommand"))
}

///|
test "run_cli grep accepts --include=*.md and --help" {
  let (c1, out1) = @mctx.run_cli(["grep", "--help"])
  assert_eq(c1, 0)
  assert_true(out1.contains("mctx grep"))
  let (c2, out2) = @mctx.run_cli([
    "grep", "--include=*.md", "Platform Operations Runbook", "fixtures",
  ])
  assert_eq(c2, 0)
  assert_true(out2.contains("runbook.md"))
}
