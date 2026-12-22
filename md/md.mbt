///|
pub(all) struct MdSection {
  index : Int
  level : Int
  title : String
  start_line : Int // 1-indexed inclusive
  end_line : Int // 1-indexed inclusive
  body_lines : Array[String]
  est_tokens : Int
}

///|
pub(all) struct MdDoc {
  frontmatter : Array[String]
  frontmatter_end_line : Int
  preamble_lines : Array[String]
  sections : Array[MdSection]
  total_lines : Int
  total_tokens : Int
}

///|
pub(all) struct MdOptions {
  outline_only : Bool
  match_queries : Array[String] // case-insensitive substring match against title or body
  section_queries : Array[String] // match against heading title or 1-based section index
  frontmatter_only : Bool
  tables_only : Bool
  tasks_only : Bool
  links_only : Bool
  max_tokens : Int
  max_line : Int
  line_numbers : Bool
}

///|
pub fn MdOptions::default() -> MdOptions {
  {
    outline_only: false,
    match_queries: [],
    section_queries: [],
    frontmatter_only: false,
    tables_only: false,
    tasks_only: false,
    links_only: false,
    max_tokens: 1200,
    max_line: 240,
    line_numbers: true,
  }
}

///|
fn ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    let code = ch.to_int()
    if code >= 65 && code <= 90 {
      buf.write_char((code + 32).unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn trim_spaces(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end && (chars[start] == ' ' || chars[start] == '\t') {
    start += 1
  }
  while end > start && (chars[end - 1] == ' ' || chars[end - 1] == '\t') {
    end -= 1
  }
  let buf = StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn detect_fence(line : String) -> (Char, Int)? {
  let chars = line.to_array()
  let mut i = 0
  while i < chars.length() && i < 3 && chars[i] == ' ' {
    i += 1
  }
  if i >= chars.length() {
    return None
  }
  let marker = chars[i]
  if marker != '`' && marker != '~' {
    return None
  }
  let mut count = 0
  while i < chars.length() && chars[i] == marker {
    count += 1
    i += 1
  }
  if count >= 3 {
    Some((marker, count))
  } else {
    None
  }
}

///|
fn is_closing_fence(line : String, marker : Char, min_len : Int) -> Bool {
  let chars = line.to_array()
  let mut i = 0
  while i < chars.length() && i < 3 && chars[i] == ' ' {
    i += 1
  }
  let mut count = 0
  while i < chars.length() && chars[i] == marker {
    count += 1
    i += 1
  }
  if count < min_len {
    return false
  }
  while i < chars.length() {
    if chars[i] != ' ' && chars[i] != '\t' {
      return false
    }
    i += 1
  }
  true
}

///|
fn parse_atx_heading(line : String) -> (Int, String)? {
  let chars = line.to_array()
  let mut i = 0
  while i < chars.length() && i < 3 && chars[i] == ' ' {
    i += 1
  }
  let mut level = 0
  while i < chars.length() && chars[i] == '#' {
    level += 1
    i += 1
  }
  if level == 0 || level > 6 {
    return None
  }
  if i < chars.length() && chars[i] != ' ' && chars[i] != '\t' {
    return None
  }
  while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
    i += 1
  }
  // Strip optional trailing closing #'s
  let mut end = chars.length()
  while end > i && (chars[end - 1] == ' ' || chars[end - 1] == '\t') {
    end -= 1
  }
  let mut hash_end = end
  while hash_end > i && chars[hash_end - 1] == '#' {
    hash_end -= 1
  }
  if hash_end < end &&
    (hash_end == i || chars[hash_end - 1] == ' ' || chars[hash_end - 1] == '\t') {
    end = hash_end
    while end > i && (chars[end - 1] == ' ' || chars[end - 1] == '\t') {
      end -= 1
    }
  }
  let buf = StringBuilder()
  for k = i; k < end; k = k + 1 {
    buf.write_char(chars[k])
  }
  Some((level, buf.to_string()))
}

///|
/// Parse Markdown text into frontmatter, preamble, and heading-delimited sections.
/// Properly ignores `#` lines inside fenced code blocks (``` or ~~~).
pub fn parse_markdown(content : String) -> MdDoc {
  let lines = @budget.split_lines(content)
  let total_lines = lines.length()
  let total_tokens = @budget.estimate_tokens(content)

  let frontmatter : Array[String] = []
  let mut idx = 0
  let mut fm_end = 0

  // Detect YAML frontmatter at line 1
  if total_lines >= 2 && trim_spaces(lines[0]) == "---" {
    let mut found_end = -1
    for j = 1; j < total_lines; j = j + 1 {
      let t = trim_spaces(lines[j])
      if t == "---" || t == "..." {
        found_end = j
        break
      }
    }
    if found_end > 0 {
      for j = 1; j < found_end; j = j + 1 {
        frontmatter.push(lines[j])
      }
      fm_end = found_end + 1
      idx = found_end + 1
    }
  }

  let preamble : Array[String] = []
  let sections : Array[MdSection] = []

  let mut in_fence = false
  let mut fence_char = '`'
  let mut fence_len = 0

  let mut cur_level = 0
  let mut cur_title = ""
  let mut cur_start = 0
  let mut cur_lines : Array[String] = []

  fn flush_section(
    sections : Array[MdSection],
    cur_level : Int,
    cur_title : String,
    cur_start : Int,
    cur_lines : Array[String],
    end_line : Int,
  ) {
    if cur_level <= 0 {
      return
    }
    let buf = StringBuilder()
    for l in cur_lines {
      buf.write_string(l)
      buf.write_char('\n')
    }
    let sec : MdSection = {
      index: sections.length() + 1,
      level: cur_level,
      title: cur_title,
      start_line: cur_start,
      end_line,
      body_lines: cur_lines,
      est_tokens: @budget.estimate_tokens(buf.to_string()),
    }
    sections.push(sec)
  }

  while idx < total_lines {
    let line = lines[idx]
    let line_no = idx + 1
    if in_fence {
      if is_closing_fence(line, fence_char, fence_len) {
        in_fence = false
      }
      if cur_level == 0 {
        preamble.push(line)
      } else {
        cur_lines.push(line)
      }
    } else {
      match detect_fence(line) {
        Some((fc, fl)) => {
          in_fence = true
          fence_char = fc
          fence_len = fl
          if cur_level == 0 {
            preamble.push(line)
          } else {
            cur_lines.push(line)
          }
        }
        None =>
          match parse_atx_heading(line) {
            Some((lvl, title)) => {
              flush_section(
                sections,
                cur_level,
                cur_title,
                cur_start,
                cur_lines,
                line_no - 1,
              )
              cur_level = lvl
              cur_title = title
              cur_start = line_no
              cur_lines = [line]
            }
            None =>
              if cur_level == 0 {
                preamble.push(line)
              } else {
                cur_lines.push(line)
              }
          }
      }
    }
    idx += 1
  }
  flush_section(
    sections, cur_level, cur_title, cur_start, cur_lines, total_lines,
  )

  {
    frontmatter,
    frontmatter_end_line: fm_end,
    preamble_lines: preamble,
    sections,
    total_lines,
    total_tokens,
  }
}

///|
fn section_matches_query(
  sec : MdSection,
  queries : Array[String],
  check_body : Bool,
) -> Bool {
  let title_low = ascii_lower(sec.title)
  for q in queries {
    let ql = ascii_lower(trim_spaces(q))
    if ql.is_empty() {
      continue
    }
    // Check numeric section index (e.g. "2" or "#2")
    let num_str = if ql.has_prefix("#") {
      let chars = ql.to_array()
      let b = StringBuilder()
      for i = 1; i < chars.length(); i = i + 1 {
        b.write_char(chars[i])
      }
      b.to_string()
    } else {
      ql
    }
    if num_str == sec.index.to_string() {
      return true
    }
    if title_low.contains(ql) {
      return true
    }
    if check_body {
      for line in sec.body_lines {
        if ascii_lower(line).contains(ql) {
          return true
        }
      }
    }
  }
  false
}

///|
fn format_outline_line(sec : MdSection) -> String {
  let indent = StringBuilder()
  for _i = 1; _i < sec.level; _i = _i + 1 {
    indent.write_string("  ")
  }
  "[\{sec.index}] \{indent.to_string()}H\{sec.level} L\{sec.start_line}-\{sec.end_line} (~\{sec.est_tokens}tok) \{sec.title}"
}

///|
fn extract_markdown_links(line : String) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n {
    if chars[i] == '[' {
      let mut j = i + 1
      let text_buf = StringBuilder()
      while j < n && chars[j] != ']' && chars[j] != '\n' {
        text_buf.write_char(chars[j])
        j += 1
      }
      if j + 1 < n && chars[j] == ']' && chars[j + 1] == '(' {
        let mut k = j + 2
        let url_buf = StringBuilder()
        while k < n && chars[k] != ')' && chars[k] != '\n' {
          url_buf.write_char(chars[k])
          k += 1
        }
        if k < n && chars[k] == ')' {
          out.push((text_buf.to_string(), url_buf.to_string()))
          i = k + 1
          continue
        }
      }
    }
    i += 1
  }
  out
}

///|
fn is_table_line(line : String) -> Bool {
  let t = trim_spaces(line)
  if !t.contains("|") {
    return false
  }
  t.has_prefix("|") || t.has_suffix("|") || t.contains(" | ")
}

///|
fn is_table_separator(line : String) -> Bool {
  let t = trim_spaces(line)
  if !t.contains("-") {
    return false
  }
  for ch in t {
    if ch != '|' && ch != '-' && ch != ':' && ch != ' ' && ch != '\t' {
      return false
    }
  }
  true
}

///|
fn table_line_to_tsv(line : String) -> String {
  let t = trim_spaces(line)
  let chars = t.to_array()
  let mut start = 0
  let mut end = chars.length()
  if start < end && chars[start] == '|' {
    start += 1
  }
  if end > start && chars[end - 1] == '|' {
    end -= 1
  }
  let cells : Array[String] = []
  let cur = StringBuilder()
  for i = start; i < end; i = i + 1 {
    if chars[i] == '|' {
      cells.push(trim_spaces(cur.to_string()))
      cur.reset()
    } else {
      cur.write_char(chars[i])
    }
  }
  cells.push(trim_spaces(cur.to_string()))
  let out = StringBuilder()
  for i = 0; i < cells.length(); i = i + 1 {
    if i > 0 {
      out.write_char('\t')
    }
    out.write_string(cells[i])
  }
  out.to_string()
}

///|
fn format_line_with_no(line_no : Int, line : String, show_no : Bool) -> String {
  if show_no {
    "\{line_no}: \{line}"
  } else {
    line
  }
}

///|
/// Render a Markdown document in a single-shot, token-budgeted format.
/// - If `outline_only`: compact heading tree with line ranges and token estimates.
/// - If `frontmatter_only` / `tables_only` / `tasks_only` / `links_only`: extract only those items.
/// - If `section_queries` or `match_queries` given: print matched sections in full (within budget)
///   AND append a compact outline of remaining sections so the agent never needs a second exploratory turn!
/// - Default (no filters): if doc fits within `max_tokens`, print it directly; otherwise print
///   frontmatter + compact outline + top sections fitting the budget!
pub fn render_markdown(
  path : String,
  content : String,
  opts : MdOptions,
) -> String {
  let doc = parse_markdown(content)
  let hash = @budget.short_sha256(content)
  let w = @budget.BudgetWriter::new(
    max_tokens=opts.max_tokens,
    max_line=opts.max_line,
  )
  w.push_meta(
    "# MD \{path} sha256:\{hash} lines:\{doc.total_lines} sections:\{doc.sections.length()} tok:~\{doc.total_tokens}",
  )

  if opts.frontmatter_only {
    if doc.frontmatter.is_empty() {
      let _ = w.push_line("(no frontmatter)")
    } else {
      for i = 0; i < doc.frontmatter.length(); i = i + 1 {
        let _ = w.push_line(
          format_line_with_no(i + 2, doc.frontmatter[i], opts.line_numbers),
        )
      }
    }
    return w.finish()
  }

  if opts.tasks_only {
    let lines = @budget.split_lines(content)
    let mut found = 0
    let mut in_fence = false
    let mut fc = '`'
    let mut fl = 0
    for i = 0; i < lines.length(); i = i + 1 {
      let l = lines[i]
      if in_fence {
        if is_closing_fence(l, fc, fl) {
          in_fence = false
        }
        continue
      }
      match detect_fence(l) {
        Some((c, n)) => {
          in_fence = true
          fc = c
          fl = n
          continue
        }
        None => ()
      }
      let t = trim_spaces(l)
      if t.has_prefix("- [ ] ") ||
        t.has_prefix("- [x] ") ||
        t.has_prefix("- [X] ") ||
        t.has_prefix("* [ ] ") ||
        t.has_prefix("* [x] ") ||
        t.has_prefix("* [X] ") {
        found += 1
        let _ = w.push_line(format_line_with_no(i + 1, t, opts.line_numbers))
      }
    }
    if found == 0 {
      let _ = w.push_line("(no tasks)")
    }
    return w.finish()
  }

  if opts.links_only {
    let lines = @budget.split_lines(content)
    let mut found = 0
    let mut in_fence = false
    let mut fc = '`'
    let mut fl = 0
    for i = 0; i < lines.length(); i = i + 1 {
      let l = lines[i]
      if in_fence {
        if is_closing_fence(l, fc, fl) {
          in_fence = false
        }
        continue
      }
      match detect_fence(l) {
        Some((c, n)) => {
          in_fence = true
          fc = c
          fl = n
          continue
        }
        None => ()
      }
      let links = extract_markdown_links(l)
      for pair in links {
        found += 1
        let (label, url) = pair
        let _ = w.push_line("L\{i + 1}\t\{label}\t\{url}")
      }
    }
    if found == 0 {
      let _ = w.push_line("(no links)")
    }
    return w.finish()
  }

  if opts.tables_only {
    let lines = @budget.split_lines(content)
    let mut found = 0
    let mut in_fence = false
    let mut fc = '`'
    let mut fl = 0
    let mut in_table = false
    for i = 0; i < lines.length(); i = i + 1 {
      let l = lines[i]
      if in_fence {
        if is_closing_fence(l, fc, fl) {
          in_fence = false
        }
        continue
      }
      match detect_fence(l) {
        Some((c, n)) => {
          in_fence = true
          fc = c
          fl = n
          continue
        }
        None => ()
      }
      if is_table_line(l) {
        if !in_table {
          found += 1
          if found > 1 {
            let _ = w.push_line("")
          }
          let _ = w.push_line("## table \{found} (L\{i + 1})")
          in_table = true
        }
        if !is_table_separator(l) {
          let _ = w.push_line(table_line_to_tsv(l))
        }
      } else {
        in_table = false
      }
    }
    if found == 0 {
      let _ = w.push_line("(no tables)")
    }
    return w.finish()
  }

  if opts.outline_only {
    if !doc.frontmatter.is_empty() {
      let _ = w.push_line(
        "FM L1-\{doc.frontmatter_end_line} (\{doc.frontmatter.length()} keys)",
      )
    }
    if doc.sections.is_empty() {
      let _ = w.push_line("(no headings)")
    } else {
      for sec in doc.sections {
        let _ = w.push_line(format_outline_line(sec))
      }
    }
    return w.finish()
  }

  let has_filter = !opts.section_queries.is_empty() ||
    !opts.match_queries.is_empty()
  if has_filter {
    // Include child subsections (level > matched parent level) until the next heading
    // of level <= matched parent level so `--section deployment` includes `### Canary` etc.
    let matched_flags = FixedArray::make(doc.sections.length(), false)
    for i = 0; i < doc.sections.length(); i = i + 1 {
      let sec = doc.sections[i]
      let hit_sec = !opts.section_queries.is_empty() &&
        section_matches_query(sec, opts.section_queries, false)
      let hit_match = !opts.match_queries.is_empty() &&
        section_matches_query(sec, opts.match_queries, true)
      if hit_sec || hit_match {
        matched_flags[i] = true
        if hit_sec {
          let parent_lvl = sec.level
          let mut j = i + 1
          while j < doc.sections.length() && doc.sections[j].level > parent_lvl {
            matched_flags[j] = true
            j += 1
          }
        }
      }
    }

    let matched : Array[MdSection] = []
    let others : Array[MdSection] = []
    for i = 0; i < doc.sections.length(); i = i + 1 {
      if matched_flags[i] {
        matched.push(doc.sections[i])
      } else {
        others.push(doc.sections[i])
      }
    }

    if matched.is_empty() {
      let _ = w.push_line("(no matching sections; showing outline)")
      for sec in doc.sections {
        let _ = w.push_line(format_outline_line(sec))
      }
      return w.finish()
    }

    // Reserve small budget for remaining outline so single-shot gives full navigation context
    let outline_reserve = if others.is_empty() {
      0
    } else {
      let est = others.length() * 14 + 12
      if est > opts.max_tokens / 4 {
        opts.max_tokens / 4
      } else {
        est
      }
    }
    let body_budget = if opts.max_tokens > outline_reserve + 40 {
      opts.max_tokens - outline_reserve
    } else {
      opts.max_tokens
    }
    let bw = @budget.BudgetWriter::new(
      max_tokens=body_budget,
      max_line=opts.max_line,
    )
    for sec in matched {
      let _ = bw.push_line(
        "--- [\{sec.index}] L\{sec.start_line}-\{sec.end_line} ---",
      )
      for j = 0; j < sec.body_lines.length(); j = j + 1 {
        let _ = bw.push_line(
          format_line_with_no(
            sec.start_line + j,
            sec.body_lines[j],
            opts.line_numbers,
          ),
        )
      }
    }
    let body_text = bw.finish()
    for l in @budget.split_lines(body_text) {
      w.push_meta(l)
    }
    if !others.is_empty() {
      w.push_meta("--- OTHER SECTIONS (outline) ---")
      for sec in others {
        let _ = w.push_line(format_outline_line(sec))
      }
    }
    return w.finish()
  }

  // Default single-shot mode:
  // If whole document fits easily in budget, emit directly; otherwise emit outline first + leading content up to budget!
  if doc.total_tokens <= opts.max_tokens || doc.sections.is_empty() {
    let lines = @budget.split_lines(content)
    for i = 0; i < lines.length(); i = i + 1 {
      let _ = w.push_line(
        format_line_with_no(i + 1, lines[i], opts.line_numbers),
      )
    }
    return w.finish()
  }

  // Document exceeds budget: always give complete compact outline first, then fill remaining budget with top sections!
  w.push_meta("--- OUTLINE ---")
  for sec in doc.sections {
    if !w.push_line(format_outline_line(sec)) {
      break
    }
  }
  if w.remaining_tokens() > 40 {
    w.push_meta("--- CONTENT (budgeted) ---")
    if !doc.frontmatter.is_empty() {
      for i = 0; i < doc.frontmatter.length(); i = i + 1 {
        let _ = w.push_line(
          format_line_with_no(i + 2, doc.frontmatter[i], opts.line_numbers),
        )
      }
    }
    for sec in doc.sections {
      if w.is_exhausted() {
        break
      }
      for j = 0; j < sec.body_lines.length(); j = j + 1 {
        if !w.push_line(
            format_line_with_no(
              sec.start_line + j,
              sec.body_lines[j],
              opts.line_numbers,
            ),
          ) {
          break
        }
      }
    }
  }
  w.finish()
}
