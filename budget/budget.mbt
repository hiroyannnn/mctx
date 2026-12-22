///|
let state_magic_header : String = "# mctx-state-v1"

///|
/// Estimate token count for mixed ASCII and CJK/multibyte text.
/// ASCII ~ 4 chars/token; non-ASCII (CJK/emoji) ~ 1.5 chars/token (approx 2/3 token per char).
pub fn estimate_tokens(text : String) -> Int {
  if text.is_empty() {
    return 0
  }
  let mut ascii_chars = 0
  let mut non_ascii_chars = 0
  for ch in text {
    if ch.to_int() < 128 {
      ascii_chars += 1
    } else {
      non_ascii_chars += 1
    }
  }
  let ascii_tok = (ascii_chars + 3) / 4
  let non_ascii_tok = (non_ascii_chars * 2 + 2) / 3
  let total = ascii_tok + non_ascii_tok
  if total == 0 {
    1
  } else {
    total
  }
}

///|
/// Clip a single line to at most `max_chars` Unicode scalar values.
/// Prevents minified JS/JSON lines from blowing up agent context windows.
pub fn clip_line(line : String, max_chars : Int) -> String {
  if max_chars <= 0 {
    return ""
  }
  let mut total = 0
  for _ in line {
    total += 1
  }
  if total <= max_chars {
    return line
  }
  let omitted = total - max_chars
  let suffix = " ...[+\{omitted} chars]"
  let mut suffix_len = 0
  for _ in suffix {
    suffix_len += 1
  }
  let keep = if max_chars > suffix_len + 8 {
    max_chars - suffix_len
  } else {
    max_chars
  }
  let buf = StringBuilder()
  let mut count = 0
  for ch in line {
    if count >= keep {
      break
    }
    buf.write_char(ch)
    count += 1
  }
  let real_omitted = total - keep
  buf.write_string(" ...[+")
  buf.write_string(real_omitted.to_string())
  buf.write_string(" chars]")
  buf.to_string()
}

///|
/// Split text into lines, stripping trailing '\r'.
pub fn split_lines(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut saw_any = false
  for ch in text {
    saw_any = true
    if ch == '\n' {
      let s = buf.to_string()
      out.push(strip_trailing_cr(s))
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  let rem = buf.to_string()
  if !rem.is_empty() || !saw_any {
    if saw_any {
      out.push(strip_trailing_cr(rem))
    }
  }
  out
}

///|
fn strip_trailing_cr(s : String) -> String {
  if s.has_suffix("\r") {
    let chars = s.to_array()
    let buf = StringBuilder()
    for i = 0; i < chars.length() - 1; i = i + 1 {
      buf.write_char(chars[i])
    }
    buf.to_string()
  } else {
    s
  }
}

///|
/// Return the first `hex_len` lowercase hex chars of SHA-256 over raw Bytes.
pub fn short_sha256_bytes(bytes : Bytes, hex_len? : Int = 12) -> String {
  let digest = sha256_bytes(bytes)
  let hex_digits = "0123456789abcdef".to_array()
  let buf = StringBuilder()
  let mut written = 0
  for i = 0; i < digest.length(); i = i + 1 {
    if written >= hex_len {
      break
    }
    let b = digest[i].to_int()
    buf.write_char(hex_digits[(b >> 4) & 0xF])
    written += 1
    if written >= hex_len {
      break
    }
    buf.write_char(hex_digits[b & 0xF])
    written += 1
  }
  buf.to_string()
}

///|
/// Encode a string into UTF-8 bytes and return the first `hex_len` lowercase hex chars of SHA-256.
pub fn short_sha256(text : String, hex_len? : Int = 12) -> String {
  short_sha256_bytes(@utf8.encode(text), hex_len~)
}

///|
/// Encode a MoonBit String into UTF-8 Bytes.
pub fn utf8_encode(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
/// Token-budgeted output accumulator.
/// Appends lines until `max_tokens` is reached, tracking omitted lines.
pub struct BudgetWriter {
  max_tokens : Int
  max_line : Int
  mut used_tokens : Int
  mut omitted_lines : Int
  buf : StringBuilder
}

///|
pub fn BudgetWriter::new(
  max_tokens? : Int = 1200,
  max_line? : Int = 240,
) -> BudgetWriter {
  {
    max_tokens,
    max_line,
    used_tokens: 0,
    omitted_lines: 0,
    buf: StringBuilder(),
  }
}

///|
pub fn BudgetWriter::remaining_tokens(self : BudgetWriter) -> Int {
  let r = self.max_tokens - self.used_tokens
  if r < 0 {
    0
  } else {
    r
  }
}

///|
pub fn BudgetWriter::is_exhausted(self : BudgetWriter) -> Bool {
  self.max_tokens > 0 && self.used_tokens >= self.max_tokens
}

///|
/// Push a line respecting `max_line` and `max_tokens`.
/// Returns true if written, false if skipped due to budget exhaustion.
pub fn BudgetWriter::push_line(self : BudgetWriter, line : String) -> Bool {
  let clipped = if self.max_line > 0 {
    clip_line(line, self.max_line)
  } else {
    line
  }
  let cost = estimate_tokens(clipped) + 1
  if self.max_tokens > 0 &&
    self.used_tokens > 0 &&
    self.used_tokens + cost > self.max_tokens {
    self.omitted_lines += 1
    return false
  }
  self.buf.write_string(clipped)
  self.buf.write_char('\n')
  self.used_tokens += cost
  true
}

///|
/// Record an omitted line without attempting to write it.
pub fn BudgetWriter::record_omitted(
  self : BudgetWriter,
  count? : Int = 1,
) -> Unit {
  if count > 0 {
    self.omitted_lines += count
  }
}

///|
/// Force-write a short metadata/header/footer line regardless of remaining budget.
pub fn BudgetWriter::push_meta(self : BudgetWriter, line : String) -> Unit {
  self.buf.write_string(line)
  self.buf.write_char('\n')
  self.used_tokens += estimate_tokens(line) + 1
}

///|
/// Finish and return accumulated text (appending a concise truncation notice if lines were omitted).
pub fn BudgetWriter::finish(self : BudgetWriter) -> String {
  if self.omitted_lines > 0 {
    self.buf.write_string("...[truncated ")
    self.buf.write_string(self.omitted_lines.to_string())
    self.buf.write_string(" lines; budget=")
    self.buf.write_string(self.max_tokens.to_string())
    self.buf.write_string("tok]\n")
  }
  self.buf.to_string()
}

///|
/// Format a single-line UNCHANGED response (~12 tokens) when hash matches.
pub fn format_unchanged(
  path : String,
  hash : String,
  line_count : Int,
  tok_est : Int,
) -> String {
  "UNCHANGED \{path} sha256:\{hash} lines:\{line_count} tok:~\{tok_est}\n"
}

///|
/// State file handle verifying format safety before writing.
pub struct StateStore {
  path : String
  entries : Map[String, String]
  valid_target : Bool
}

///|
/// Load a state file safely. Refuses symlinks and existing files that do not start with `# mctx-state-v1` (unless empty).
pub fn load_state_store(state_path : String) -> StateStore {
  let m : Map[String, String] = Map([])
  if state_path.is_empty() {
    return { path: "", entries: m, valid_target: false, }
  }
  if @sysfs.is_symlink(state_path) {
    return { path: state_path, entries: m, valid_target: false, }
  }
  if !@sysfs.path_exists(state_path) {
    return { path: state_path, entries: m, valid_target: true, }
  }
  if !@sysfs.is_file_nofollow(state_path) {
    return { path: state_path, entries: m, valid_target: false, }
  }
  let content = match @sysfs.read_file_to_string(state_path) {
    Some(s) => s
    None => return { path: state_path, entries: m, valid_target: false, }
  }
  let lines = split_lines(content)
  if lines.is_empty() {
    return { path: state_path, entries: m, valid_target: true, }
  }
  if lines[0] != state_magic_header {
    // Refuse to clobber an unrelated existing file!
    return { path: state_path, entries: m, valid_target: false, }
  }
  for i = 1; i < lines.length(); i = i + 1 {
    let line = lines[i]
    if line.is_empty() {
      continue
    }
    match split_tab_once(line) {
      Some((k, v)) => m[k] = v
      None => ()
    }
  }
  { path: state_path, entries: m, valid_target: true, }
}

///|
/// Save state atomically with 0600 permissions if and only if `valid_target` is true.
pub fn save_state_store(store : StateStore) -> Bool {
  if !store.valid_target || store.path.is_empty() {
    return false
  }
  let buf = StringBuilder()
  buf.write_string(state_magic_header)
  buf.write_char('\n')
  store.entries.each(fn(k, v) {
    buf.write_string(k)
    buf.write_char('\t')
    buf.write_string(v)
    buf.write_char('\n')
  })
  @sysfs.write_state_file_atomic(store.path, buf.to_string())
}

///|
/// Legacy helper kept for tests: load map directly.
pub fn load_state_map(state_path : String) -> Map[String, String] {
  load_state_store(state_path).entries
}

///|
/// Legacy helper kept for tests: save map directly via StateStore.
pub fn save_state_map(state_path : String, m : Map[String, String]) -> Unit {
  let store = load_state_store(state_path)
  if store.valid_target {
    let _ = save_state_store({ ..store, entries: m, })
  }
}

///|
fn split_tab_once(s : String) -> (String, String)? {
  let chars = s.to_array()
  let mut idx = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '\t' {
      idx = i
      break
    }
  }
  if idx < 0 {
    return None
  }
  let left = StringBuilder()
  for i = 0; i < idx; i = i + 1 {
    left.write_char(chars[i])
  }
  let right = StringBuilder()
  for i = idx + 1; i < chars.length(); i = i + 1 {
    right.write_char(chars[i])
  }
  Some((left.to_string(), right.to_string()))
}

///|
/// Sanitize a cache key so it contains no tabs or newlines.
pub fn make_cache_key(path : String, query_sig : String) -> String {
  let raw = "\{query_sig}::\{path}"
  let buf = StringBuilder()
  for ch in raw {
    if ch == '\t' || ch == '\n' || ch == '\r' {
      buf.write_char(' ')
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
/// Check whether a file content hash matches either `known_hash` or the persisted state map
/// under `cache_key` (which MUST include query parameters, not just path).
/// If unchanged, returns `Some(UNCHANGED line)`. Otherwise updates state map (in memory) and returns `None`.
pub fn check_or_update_hash(
  path : String,
  content : String,
  known_hash : String,
  state_map : Map[String, String],
  cache_key? : String = "",
) -> (String, String?) {
  let key = if cache_key.is_empty() { path } else { cache_key }
  let hash = short_sha256(content)
  let lines = split_lines(content)
  let tok = estimate_tokens(content)
  if !known_hash.is_empty() && hash == known_hash {
    return (hash, Some(format_unchanged(path, hash, lines.length(), tok)))
  }
  match state_map.get(key) {
    Some(prev) =>
      if prev == hash {
        return (hash, Some(format_unchanged(path, hash, lines.length(), tok)))
      }
    None => ()
  }
  state_map[key] = hash
  (hash, None)
}
