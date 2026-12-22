///|
priv struct Report {
  buf : StringBuilder
  max_tokens : Int
  width : Int
  mut cost : Int
  mut stopped : Bool
  mut tabular : Bool
}

///|
fn Report::new(opts : DataOptions) -> Report {
  {
    buf: StringBuilder(),
    max_tokens: opts.max_tokens,
    width: opts.max_line,
    cost: 0,
    stopped: false,
    tabular: false,
  }
}

///|
fn clean(s : String) -> String {
  if !s.contains_any(chars="\t\r\n") {
    return s
  }
  s
  .replace_all(old="\r\n", new=" ")
  .replace_all(old="\r", new=" ")
  .replace_all(old="\n", new=" ")
  .replace_all(old="\t", new=" ")
}

///|
fn clip(s : String, width : Int) -> String {
  if width <= 0 || s.length() <= width {
    return s
  }
  guard s.offset_of_nth_char(width) is Some(end) && end < s.length() else {
    return s
  }
  String::from_iter(s.iter().take(width - 1)) + "…"
}

///|
fn Report::line(self : Report, line : String) -> Unit {
  if self.stopped {
    return
  }
  let clipped = clip(line, self.width)
  self.buf.write_string(clipped)
  self.buf.write_char('\n')
  if self.max_tokens > 0 {
    self.cost += @budget.estimate_tokens(clipped) + 1
    if self.cost > self.max_tokens {
      self.cost = @budget.estimate_tokens(self.buf.to_string())
      self.stopped = self.cost > self.max_tokens
    }
  }
}

///|
fn Report::tsv(self : Report, cells : Array[String]) -> Unit {
  self.tabular = true
  let values = cells.map(clean)
  let mut available = self.width - (values.length() - 1)
  if self.width > 0 && available >= values.length() {
    let lengths = values.map(s => s.char_length())
    lengths.sort()
    for i, n in lengths {
      let share = available / (lengths.length() - i)
      if n > share {
        self.line(values.map(s => clip(s, share)).join("\t"))
        return
      }
      available -= n
    }
  }
  self.line(values.join("\t"))
}

///|
/// BudgetWriter allows its first line and omission notice to exceed the limit.
/// Count both here, even when the entire budget is smaller than the header.
fn Report::finish(self : Report) -> String {
  let text = self.buf.to_string()
  if !self.stopped {
    return text
  }
  let mark = clip("# truncated", self.width) + "\n"
  if @budget.estimate_tokens(mark) >= self.max_tokens {
    return String::make(if self.width > 0 { self.width.min(3) } else { 3 }, '.') +
      "\n"
  }
  let mut low = 0
  let mut high = text.char_length()
  while low < high {
    let mid = low + (high - low + 1) / 2
    let prefix = String::from_iter(text.iter().take(mid))
    if @budget.estimate_tokens(prefix + "\n" + mark) <= self.max_tokens {
      low = mid
    } else {
      high = mid - 1
    }
  }
  let prefix = String::from_iter(text.iter().take(low))
  if self.tabular && prefix.rev_before("\n") is Some(whole_rows) {
    return whole_rows.to_owned() + "\n" + mark
  }
  if prefix.has_suffix("\n") {
    prefix + mark
  } else {
    prefix + "\n" + mark
  }
}

///|
fn type_name(value : Json) -> String {
  match value {
    Null => "null"
    True | False => "bool"
    Number(_) => "number"
    String(_) => "string"
    Array(_) => "array"
    Object(_) => "object"
  }
}

///|
fn value_text(value : Json) -> String {
  match value {
    String(s) => s
    _ => value.stringify()
  }
}

///|
fn summary(value : Json) -> String {
  match value {
    Array(items) => "array[\{items.length()}]"
    Object(fields) => "object{\{fields.length()}}"
    _ => clip(clean(value_text(value)), 48)
  }
}

///|
fn render_tree(
  out : Report,
  node : Json,
  path : String,
  depth : Int,
  schema_only : Bool,
) -> Unit {
  if out.stopped {
    return
  }
  match node {
    Object(fields) => {
      if depth > 0 {
        out.line("\{path}: \{summary(node)}")
      } else if fields.is_empty() {
        out.line(summary(node))
      }
      if depth < 4 {
        for key, v in fields {
          if out.stopped {
            break
          }
          let child = if path.is_empty() {
            clean(key)
          } else {
            path + "." + clean(key)
          }
          render_tree(out, v, child, depth + 1, schema_only)
        }
      }
    }
    Array(items) => {
      out.line("\{path}: \{summary(node)}")
      if depth < 4 && !items.is_empty() {
        render_tree(out, items[0], path + "[]", depth + 1, true)
      }
    }
    _ => {
      let sample = if schema_only { "" } else { " = " + summary(node) }
      out.line("\{path}: \{type_name(node)}\{sample}")
    }
  }
}
