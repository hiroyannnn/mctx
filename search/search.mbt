///|
pub(all) struct GrepOptions {
  ignore_case : Bool
  extensions : Array[String] // e.g. [".mbt", ".ts"]
  include_all : Bool // if false, skip .git, node_modules, _build, dist, target, lockfiles
  max_per_file : Int
  max_tokens : Int
  max_line : Int
  files_only : Bool
}

///|
pub fn GrepOptions::default() -> GrepOptions {
  {
    ignore_case: false,
    extensions: [],
    include_all: false,
    max_per_file: 12,
    max_tokens: 1200,
    max_line: 160,
    files_only: false,
  }
}

///|
pub(all) struct SliceRange {
  start_line : Int // 1-indexed inclusive
  end_line : Int // 1-indexed inclusive (0 = end of file)
}

///|
pub(all) struct SliceOptions {
  ranges : Array[SliceRange]
  max_tokens : Int
  max_line : Int
  line_numbers : Bool
}

///|
pub fn SliceOptions::default() -> SliceOptions {
  { ranges: [], max_tokens: 1200, max_line: 240, line_numbers: true, }
}

///|
fn ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    let c = ch.to_int()
    if c >= 65 && c <= 90 {
      buf.write_char((c + 32).unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn should_skip_dir(name : String, include_all : Bool) -> Bool {
  if include_all {
    return false
  }
  name == ".git" ||
  name == "node_modules" ||
  name == "_build" ||
  name == ".mooncakes" ||
  name == "target" ||
  name == "dist" ||
  name == "build" ||
  name == ".next" ||
  name == ".venv" ||
  name == "__pycache__" ||
  name == "DerivedData" ||
  name == ".cache"
}

///|
/// Return true for common local secret/key filenames excluded from default `grep`
/// (since `mctx grep` does not parse `.gitignore`). Pass `--all` to override.
pub fn is_sensitive_secret_filename(name : String) -> Bool {
  let low = ascii_lower(name)
  if low == ".env" || low.has_prefix(".env.") {
    // Allow common non-secret templates
    return !(low == ".env.example" ||
      low == ".env.sample" ||
      low == ".env.template" ||
      low == ".env.dist" ||
      low == ".env.defaults")
  }
  low.has_suffix(".pem") ||
  low.has_suffix(".key") ||
  low.has_suffix(".p12") ||
  low.has_suffix(".pfx") ||
  low == "id_rsa" ||
  low == "id_ed25519" ||
  low == "id_ecdsa" ||
  low == "id_dsa" ||
  low == ".netrc" ||
  low == ".npmrc" ||
  low == ".pypirc"
}

///|
fn should_skip_file(name : String, include_all : Bool) -> Bool {
  if include_all {
    return false
  }
  if is_sensitive_secret_filename(name) {
    return true
  }
  let low = ascii_lower(name)
  low == "package-lock.json" ||
  low == "pnpm-lock.yaml" ||
  low == "yarn.lock" ||
  low == "cargo.lock" ||
  low.has_suffix(".min.js") ||
  low.has_suffix(".min.css") ||
  low.has_suffix(".map") ||
  low.has_suffix(".png") ||
  low.has_suffix(".jpg") ||
  low.has_suffix(".jpeg") ||
  low.has_suffix(".webp") ||
  low.has_suffix(".gif") ||
  low.has_suffix(".pdf") ||
  low.has_suffix(".zip") ||
  low.has_suffix(".gz") ||
  low.has_suffix(".wasm") ||
  low.has_suffix(".mp4") ||
  low.has_suffix(".mov") ||
  low.has_suffix(".wav") ||
  low.has_suffix(".mp3") ||
  low.has_suffix(".sqlite") ||
  low.has_suffix(".db") ||
  low.has_suffix(".o") ||
  low.has_suffix(".a") ||
  low.has_suffix(".dylib")
}

///|
fn matches_ext(name : String, exts : Array[String]) -> Bool {
  if exts.is_empty() {
    return true
  }
  let low = ascii_lower(name)
  for e in exts {
    let el = ascii_lower(e)
    let dot_ext = if el.has_prefix(".") { el } else { "." + el }
    if low.has_suffix(dot_ext) {
      return true
    }
  }
  false
}

///|
fn looks_binary(bytes : Bytes) -> Bool {
  let check_len = if bytes.length() < 512 { bytes.length() } else { 512 }
  for i = 0; i < check_len; i = i + 1 {
    if bytes[i] == (0).to_byte() {
      return true
    }
  }
  false
}

///|
fn join_path(dir : String, entry : String) -> String {
  if dir == "." {
    entry
  } else if dir.has_suffix("/") {
    dir + entry
  } else {
    dir + "/" + entry
  }
}

///|
fn collect_files(
  path : String,
  opts : GrepOptions,
  out : Array[String],
) -> Unit {
  if @sysfs.is_file(path) {
    out.push(path)
    return
  }
  if !@sysfs.is_dir(path) {
    return
  }
  collect_dir_recursive(path, opts, out)
}

///|
fn collect_dir_recursive(
  dir : String,
  opts : GrepOptions,
  out : Array[String],
) -> Unit {
  let entries = @sysfs.read_dir(dir)
  for name in entries {
    let full = join_path(dir, name)
    if @sysfs.is_symlink(full) {
      continue
    }
    if @sysfs.is_dir_nofollow(full) {
      if !should_skip_dir(name, opts.include_all) {
        collect_dir_recursive(full, opts, out)
      }
    } else if @sysfs.is_file_nofollow(full) {
      if !should_skip_file(name, opts.include_all) &&
        matches_ext(name, opts.extensions) {
        out.push(full)
      }
    }
  }
}

///|
/// Split a `a|b|c` multi-term query into non-empty OR terms.
pub fn split_or_terms(pattern : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in pattern {
    if ch == '|' {
      let t = buf.to_string()
      if !t.is_empty() {
        out.push(t)
      }
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  let rem = buf.to_string()
  if !rem.is_empty() {
    out.push(rem)
  }
  out
}

///|
fn line_matches_any(
  line : String,
  terms : Array[String],
  ignore_case : Bool,
) -> Bool {
  let target = if ignore_case { ascii_lower(line) } else { line }
  for term in terms {
    if target.contains(term) {
      return true
    }
  }
  false
}

///|
/// Budgeted, file-grouped, line-clipped recursive search.
/// Supports OR patterns separated by `|`.
pub fn grep_paths(
  pattern : String,
  paths : Array[String],
  opts : GrepOptions,
) -> String {
  let raw_terms = split_or_terms(pattern)
  let terms : Array[String] = []
  for t in raw_terms {
    terms.push(if opts.ignore_case { ascii_lower(t) } else { t })
  }
  if terms.is_empty() {
    return "# GREP empty pattern\n"
  }

  let files : Array[String] = []
  let roots = if paths.is_empty() { ["."] } else { paths }
  for p in roots {
    collect_files(p, opts, files)
  }

  let w = @budget.BudgetWriter::new(
    max_tokens=opts.max_tokens,
    max_line=opts.max_line,
  )
  let mut matched_files = 0
  let mut total_matches = 0
  let mut hidden_matches = 0
  let mut hidden_files = 0
  let mut budget_hit = false

  w.push_meta("# GREP \"\{pattern}\" scanned:\{files.length()} files")

  for f in files {
    let content = match @sysfs.read_file_to_bytes(f) {
      None => continue
      Some(bytes) => {
        if looks_binary(bytes) {
          continue
        }
        @sysfs.decode_utf8_lossy(bytes)
      }
    }
    let lines = @budget.split_lines(content)
    let file_hits : Array[(Int, String)] = []
    for i = 0; i < lines.length(); i = i + 1 {
      if line_matches_any(lines[i], terms, opts.ignore_case) {
        file_hits.push((i + 1, lines[i]))
      }
    }
    if file_hits.is_empty() {
      continue
    }
    matched_files += 1
    total_matches += file_hits.length()

    if budget_hit {
      hidden_files += 1
      hidden_matches += file_hits.length()
      continue
    }

    if opts.files_only {
      if !w.push_line("\{f} (\{file_hits.length()})") {
        budget_hit = true
        hidden_files += 1
        hidden_matches += file_hits.length()
      }
      continue
    }

    if !w.push_line("== \{f} (\{file_hits.length()}) ==") {
      budget_hit = true
      hidden_files += 1
      hidden_matches += file_hits.length()
      continue
    }
    let cap = if opts.max_per_file > 0 && file_hits.length() > opts.max_per_file {
      opts.max_per_file
    } else {
      file_hits.length()
    }
    for j = 0; j < cap; j = j + 1 {
      let (lno, text) = file_hits[j]
      if !w.push_line("  \{lno}: \{text}") {
        budget_hit = true
        hidden_matches += file_hits.length() - j
        break
      }
    }
    if !budget_hit && file_hits.length() > cap {
      let rem = file_hits.length() - cap
      hidden_matches += rem
      let _ = w.push_line("  ... (+\{rem} more in file)")
    }
  }

  if total_matches == 0 {
    let _ = w.push_line("(no matches)")
  } else if hidden_matches > 0 {
    w.push_meta(
      "# SUMMARY matched:\{total_matches} in \{matched_files} files (+\{hidden_matches} omitted across \{hidden_files} more files)",
    )
  } else {
    w.push_meta("# SUMMARY matched:\{total_matches} in \{matched_files} files")
  }
  w.finish()
}

///|
/// Strict range parser: returns `None` if any range token is malformed.
pub fn parse_ranges_strict(spec : String) -> Array[SliceRange]? {
  let out : Array[SliceRange] = []
  if spec.is_empty() {
    return Some(out)
  }
  let parts : Array[String] = []
  let buf = StringBuilder()
  for ch in spec {
    if ch == ',' {
      parts.push(buf.to_string())
      buf.reset()
    } else if ch != ' ' && ch != '\t' {
      buf.write_char(ch)
    }
  }
  parts.push(buf.to_string())

  for p in parts {
    if p.is_empty() {
      return None
    }
    let chars = p.to_array()
    let mut colon = -1
    for i = 0; i < chars.length(); i = i + 1 {
      if chars[i] == ':' || chars[i] == '-' {
        if colon >= 0 {
          return None
        }
        colon = i
      }
    }
    if colon < 0 {
      let n = parse_pos_int(p)
      if n <= 0 {
        return None
      }
      out.push({ start_line: n, end_line: n, })
    } else {
      let left = StringBuilder()
      for i = 0; i < colon; i = i + 1 {
        left.write_char(chars[i])
      }
      let right = StringBuilder()
      for i = colon + 1; i < chars.length(); i = i + 1 {
        right.write_char(chars[i])
      }
      let ls = left.to_string()
      let rs = right.to_string()
      if ls.is_empty() && rs.is_empty() {
        return None
      }
      let s = if ls.is_empty() {
        1
      } else {
        let v = parse_pos_int(ls)
        if v <= 0 {
          return None
        }
        v
      }
      let e = if rs.is_empty() {
        0
      } else {
        let v = parse_pos_int(rs)
        if v <= 0 {
          return None
        }
        v
      }
      if e > 0 && s > e {
        return None
      }
      out.push({ start_line: s, end_line: e, })
    }
  }
  Some(out)
}

///|
/// Parse range specs like `1:80,120:160` or `50:` or `:40` into SliceRange array.
pub fn parse_ranges(spec : String) -> Array[SliceRange] {
  match parse_ranges_strict(spec) {
    Some(rs) => rs
    None => []
  }
}

///|
fn parse_pos_int(s : String) -> Int {
  if s.is_empty() {
    return 0
  }
  let mut acc = 0
  for ch in s {
    let c = ch.to_int()
    if c < 48 || c > 57 {
      return 0
    }
    acc = acc * 10 + (c - 48)
  }
  acc
}

///|
/// Token-budgeted, line-clipped file slicer supporting multiple line ranges in one call.
pub fn slice_content(
  path : String,
  content : String,
  opts : SliceOptions,
) -> String {
  let lines = @budget.split_lines(content)
  let total_lines = lines.length()
  let hash = @budget.short_sha256(content)
  let tok = @budget.estimate_tokens(content)
  let w = @budget.BudgetWriter::new(
    max_tokens=opts.max_tokens,
    max_line=opts.max_line,
  )
  w.push_meta("# SLICE \{path} sha256:\{hash} lines:\{total_lines} tok:~\{tok}")

  let ranges = if opts.ranges.is_empty() {
    [{ start_line: 1, end_line: total_lines, }]
  } else {
    opts.ranges
  }

  for r_idx = 0; r_idx < ranges.length(); r_idx = r_idx + 1 {
    let r = ranges[r_idx]
    let start = if r.start_line < 1 { 1 } else { r.start_line }
    let end = if r.end_line <= 0 || r.end_line > total_lines {
      total_lines
    } else {
      r.end_line
    }
    if start > total_lines || start > end {
      continue
    }
    if w.is_exhausted() {
      w.record_omitted(count=end - start + 1)
      continue
    }
    if ranges.length() > 1 {
      let _ = w.push_line("--- L\{start}-\{end} ---")
    }
    for ln = start; ln <= end; ln = ln + 1 {
      let line = lines[ln - 1]
      let formatted = if opts.line_numbers { "\{ln}: \{line}" } else { line }
      if !w.push_line(formatted) {
        let rem = end - ln
        if rem > 0 {
          w.record_omitted(count=rem)
        }
        break
      }
    }
  }
  w.finish()
}
