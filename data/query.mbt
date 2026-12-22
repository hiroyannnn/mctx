///|
fn lookup(root : Json, path : String) -> Json? {
  if root is Object(fields) {
    if fields.get(path) is Some(value) {
      return Some(value)
    }
    if !path.contains(".") {
      return None
    }
  }
  let mut node = root
  for part in path.split(".") {
    node = match node {
      Object(obj) => {
        guard obj.get_from_string(part) is Some(child) else { return None }
        child
      }
      Array(items) => {
        if part.is_empty() || !part.iter().all(c => c.is_ascii_digit()) {
          return None
        }
        let index = @string.parse_int(part, base=10) catch { _ => return None }
        guard items.get(index) is Some(child) else { return None }
        child
      }
      _ => return None
    }
  }
  Some(node)
}

///|
fn row_value(row : Json, key : String) -> Json? {
  if key == "value" && !(row is Object(_)) {
    Some(row)
  } else {
    lookup(row, key)
  }
}

///|
priv enum Operator {
  Equal
  NotEqual
  Contains
}

///|
priv struct Predicate {
  key : String
  op : Operator
  value : String
}

///|
fn parse_predicate(expr : String) -> Predicate? {
  guard expr.find_by(c => c == '=' || c == '~') is Some(i) else { return None }
  let left = expr[:i]
  let value = expr[i + 1:].to_owned()
  let (key, op) = if expr.get_char(i) == Some('~') {
    (left, Contains)
  } else if left.strip_suffix("!") is Some(name) {
    (name, NotEqual)
  } else {
    (left, Equal)
  }
  if key.is_blank() {
    return None
  }
  Some({
    key: key.trim().to_owned(),
    op,
    value: if op is Contains {
      fold_text(value)
    } else {
      value
    },
  })
}

///|
fn Predicate::matches(self : Predicate, row : Json) -> Bool {
  guard row_value(row, self.key) is Some(v) else { return false }
  let s = value_text(v)
  match self.op {
    Equal => s == self.value
    NotEqual => s != self.value
    Contains => fold_text(s).contains(self.value)
  }
}

///|
fn nonempty(value : Json) -> Bool {
  match value {
    Null => false
    String(s) => !s.is_empty()
    _ => true
  }
}

///|
fn render_stats(out : Report, rows : Array[Json], key : String) -> Unit {
  let counts : Map[String, Int] = Map([])
  let mut filled = 0
  for row in rows {
    if row_value(row, key) is Some(v) && nonempty(v) {
      let text = value_text(v)
      counts[text] = counts.get_or_default(text, 0) + 1
      filled += 1
    }
  }
  out.line(
    "# stats \{clean(key)} rows:\{rows.length()} non-empty:\{filled} unique:\{counts.length()}",
  )
  out.tsv(["count", "value"])
  let pairs = counts.to_array()
  pairs.sort_by((a, b) => {
    if a.1 == b.1 {
      a.0.compare(b.0)
    } else {
      b.1.compare(a.1)
    }
  })
  for (text, n) in pairs.iter().take(20) {
    if out.stopped {
      break
    }
    out.tsv([n.to_string(), text])
  }
}

///|
fn row_columns(rows : Array[Json]) -> Array[String] {
  let names : Map[String, Bool] = Map([])
  for row in rows {
    match row {
      Object(fields) =>
        for name in fields.keys() {
          names[name] = true
        }
      _ => names["value"] = true
    }
  }
  names.keys().to_array()
}

///|
fn inferred_type(v : Json, delimited : Bool) -> String {
  if delimited && v is String(s) {
    if s == "true" || s == "false" {
      return "bool"
    }
    if s.get_char(0) is Some(c) && (c == '-' || c.is_ascii_digit()) {
      let n = @string.parse_double(s) catch { _ => return "string" }
      if !n.is_inf() && !n.is_nan() {
        return "number"
      }
    }
  }
  type_name(v)
}

///|
fn render_columns(
  out : Report,
  rows : Array[Json],
  keys : Array[String],
  delimited : Bool,
) -> Unit {
  out.tsv(["column", "type", "non-empty", "sample"])
  for key in keys {
    if out.stopped {
      break
    }
    let mut kind = "null"
    let mut sample = ""
    let mut count = 0
    for row in rows {
      if row_value(row, key) is Some(v) && nonempty(v) {
        let t = inferred_type(v, delimited)
        if count == 0 {
          kind = t
          sample = summary(v)
        } else if kind != t {
          kind = "mixed"
        }
        count += 1
      }
    }
    out.tsv([key, kind, count.to_string(), sample])
  }
}

///|
fn object_rows(
  fields : Map[String, Json],
  opts : DataOptions,
  predicates : Array[Predicate],
) -> Array[Json] {
  let root = Json::object(fields)
  let keys = opts.select_cols.copy()
  if !opts.stats_col.is_empty() {
    keys.push(opts.stats_col)
  }
  for p in predicates {
    keys.push(p.key)
  }
  for key in keys {
    if fields.contains(key) ||
      (key.before(".") is Some(k) && fields.get_from_string(k) is Some(_)) {
      return [root]
    }
  }
  let mut table : Array[Json]? = None
  for entry in fields.values() {
    if entry is Array(items) &&
      !items.is_empty() &&
      items.all(v => v is Object(_)) {
      if table is Some(_) {
        return [root]
      }
      table = Some(items)
    }
  }
  if table is Some(items) &&
    (
      keys.is_empty() ||
      items.any(row => keys.any(k => lookup(row, k) is Some(_)))
    ) {
    return items
  }
  [root]
}

///|
fn render_rows(
  out : Report,
  doc : Document,
  opts : DataOptions,
  preview : Bool,
  fmt : DataFormat,
) -> Unit {
  let predicates = []
  for expr in opts.where_exprs {
    guard parse_predicate(expr) is Some(predicate) else {
      out.line("# error: invalid where expression")
      return
    }
    predicates.push(predicate)
  }
  let rows = match doc.root {
    Array(items) => items
    Object(fields) => object_rows(fields, opts, predicates)
    _ => [doc.root]
  }
  let matches = if predicates.is_empty() {
    rows
  } else {
    rows.filter(row => predicates.all(p => p.matches(row)))
  }
  if !opts.stats_col.is_empty() {
    render_stats(out, matches, opts.stats_col)
    return
  }
  let keys = if !opts.select_cols.is_empty() {
    opts.select_cols
  } else if !doc.columns.is_empty() {
    doc.columns
  } else {
    row_columns(rows)
  }
  if opts.schema_only {
    render_columns(out, matches, keys, fmt == Csv || fmt == Tsv)
    return
  }
  if preview {
    out.line("# columns:\{keys.length()} rows:\{matches.length()}")
  }
  if keys.is_empty() || out.stopped {
    return
  }
  out.tsv(keys)
  let mut count = matches.length()
  if opts.limit > 0 {
    count = count.min(opts.limit)
  }
  if preview {
    count = count.min(20)
  }
  if opts.tail > 0 {
    count = count.min(opts.tail)
  }
  let start = if opts.tail > 0 { matches.length() - count } else { 0 }
  for i = start; i < start + count && !out.stopped; i = i + 1 {
    let row = matches[i]
    let fields = keys.map(key => {
      match row_value(row, key) {
        Some(Null) | None => ""
        Some(v) if preview && (v is Array(_) || v is Object(_)) => summary(v)
        Some(v) => value_text(v)
      }
    })
    out.tsv(fields)
  }
}
