///|
test "parse_ranges handles single, multi, and open-ended ranges" {
  let rs = @search.parse_ranges("1:10,25:30,40:")
  assert_eq(rs.length(), 3)
  assert_eq(rs[0].start_line, 1)
  assert_eq(rs[0].end_line, 10)
  assert_eq(rs[1].start_line, 25)
  assert_eq(rs[1].end_line, 30)
  assert_eq(rs[2].start_line, 40)
  assert_eq(rs[2].end_line, 0)
}

///|
test "slice_content extracts multiple ranges and clips minified lines" {
  let long_line = String::make(300, 'x')
  let content = "line1\nline2\n\{long_line}\nline4\nline5\n"
  let out = @search.slice_content("sample.txt", content, {
    ranges: @search.parse_ranges("1:1,3:4"),
    max_tokens: 500,
    max_line: 40,
    line_numbers: true,
  })
  assert_true(out.contains("1: line1"))
  assert_true(out.contains("--- L3-4 ---"))
  assert_true(out.contains("...[+279 chars]"))
  assert_true(out.contains("4: line4"))
  assert_true(!out.contains("line2"))
  assert_true(!out.contains("line5"))
}

///|
test "grep_paths groups matches by file and clips long lines" {
  let p = "/tmp/mctx_grep_test_file.txt"
  let long_hit = "needle " + String::make(250, 'a')
  assert_true(
    @sysfs.write_string_to_file(p, "alpha\n\{long_hit}\nomega\nother needle\n"),
  )
  let out = @search.grep_paths("needle|omega", [p], {
    ..@search.GrepOptions::default(),
    max_line: 50,
  })
  assert_true(out.contains("== /tmp/mctx_grep_test_file.txt (3) =="))
  assert_true(out.contains("2: needle"))
  assert_true(out.contains("3: omega"))
  assert_true(out.contains("chars]"))
}

///|
test "is_sensitive_secret_filename excludes local secrets but allows templates" {
  assert_true(@search.is_sensitive_secret_filename(".env"))
  assert_true(@search.is_sensitive_secret_filename(".env.local"))
  assert_true(@search.is_sensitive_secret_filename(".env.production"))
  assert_true(@search.is_sensitive_secret_filename("server.key"))
  assert_true(@search.is_sensitive_secret_filename("ca.pem"))
  assert_true(@search.is_sensitive_secret_filename("id_ed25519"))
  assert_true(@search.is_sensitive_secret_filename(".npmrc"))
  assert_true(!@search.is_sensitive_secret_filename(".env.example"))
  assert_true(!@search.is_sensitive_secret_filename(".env.sample"))
  assert_true(!@search.is_sensitive_secret_filename("app.ts"))
}
