///|
test "estimate_tokens handles ASCII and CJK" {
  assert_eq(@budget.estimate_tokens(""), 0)
  assert_eq(@budget.estimate_tokens("hello world!"), 3)
  let jp = @budget.estimate_tokens("日本語のテスト文字列")
  assert_true(jp >= 6 && jp <= 10)
}

///|
test "clip_line preserves short lines and clips long lines" {
  assert_eq(@budget.clip_line("short", 10), "short")
  assert_eq(
    @budget.clip_line("0123456789abcdef", 10),
    "0123456789 ...[+6 chars]",
  )
}

///|
test "short_sha256 matches known SHA-256 prefix for abc" {
  // SHA-256("abc") = ba7816bf8f01cfea414140de5dae2223...
  assert_eq(@budget.short_sha256("abc"), "ba7816bf8f01")
}

///|
test "BudgetWriter stops cleanly at token budget" {
  let w = @budget.BudgetWriter::new(max_tokens=18, max_line=80)
  assert_true(w.push_line("first line of content here"))
  assert_true(w.push_line("second line of content here"))
  let third = w.push_line("third line should exceed the strict budget")
  assert_true(!third)
  let out = w.finish()
  assert_true(out.contains("truncated 1 lines"))
}

///|
test "check_or_update_hash detects unchanged reads" {
  let state : Map[String, String] = Map([])
  let (h1, u1) = @budget.check_or_update_hash(
    "README.md", "hello\nworld\n", "", state,
  )
  assert_true(u1 is None)
  let (h2, u2) = @budget.check_or_update_hash(
    "README.md", "hello\nworld\n", "", state,
  )
  assert_eq(h1, h2)
  match u2 {
    Some(msg) => assert_true(msg.contains("UNCHANGED README.md"))
    None => fail("expected UNCHANGED")
  }
}
