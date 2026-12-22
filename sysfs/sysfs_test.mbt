///|
test "sysfs read/write roundtrip in /tmp" {
  let p = "/tmp/mctx_sysfs_test_roundtrip.txt"
  assert_true(@sysfs.write_string_to_file(p, "hello 日本語\nline2\n"))
  assert_true(@sysfs.path_exists(p))
  assert_true(@sysfs.is_file(p))
  assert_true(!@sysfs.is_dir(p))
  assert_eq(@sysfs.read_file_to_string(p), Some("hello 日本語\nline2\n"))
}

///|
test "sysfs read_dir lists /tmp" {
  assert_true(@sysfs.is_dir("/tmp"))
  let items = @sysfs.read_dir("/tmp")
  assert_true(items.length() > 0)
}
