///|
pub(all) enum DataFormat {
  Auto
  Json
  Jsonl
  Tsv
  Csv
  Toml
} derive(Eq)

///|
pub(all) struct DataOptions {
  format : DataFormat
  schema_only : Bool
  select_cols : Array[String]
  where_exprs : Array[String]
  get_path : String
  stats_col : String
  limit : Int
  tail : Int
  max_tokens : Int
  max_line : Int
}

///|
pub fn DataOptions::default() -> DataOptions {
  {
    format: Auto,
    schema_only: false,
    select_cols: [],
    where_exprs: [],
    get_path: "",
    stats_col: "",
    limit: 50,
    tail: 0,
    max_tokens: 1200,
    max_line: 200,
  }
}

///|
fn DataFormat::label(self : DataFormat) -> String {
  match self {
    Auto => "auto"
    Json => "json"
    Jsonl => "jsonl"
    Tsv => "tsv"
    Csv => "csv"
    Toml => "toml"
  }
}

///|
priv struct Document {
  root : Json
  columns : Array[String]
  invalid : Int
}

///|
fn detect_format(path : String, content : String) -> DataFormat {
  let name = path.to_lower()
  if name.has_suffix(".json") {
    return Json
  }
  if name.has_suffix(".jsonl") || name.has_suffix(".ndjson") {
    return Jsonl
  }
  if name.has_suffix(".tsv") {
    return Tsv
  }
  if name.has_suffix(".csv") {
    return Csv
  }
  if name.has_suffix(".toml") {
    return Toml
  }
  let text = content.trim_start()
  if text.has_prefix("{") || text.has_prefix("[") {
    let mut count = 0
    for line in text.split("\n") {
      if line.is_blank() {
        continue
      }
      if !@json.valid(line) {
        count = 0
        break
      }
      count += 1
    }
    if count > 1 {
      return Jsonl
    }
    if text.has_prefix("{") || @json.valid(text) {
      return Json
    }
  }
  for line in text.split("\n") {
    let head = line.trim()
    if head.is_empty() || head.has_prefix("#") {
      continue
    }
    if head.contains("\t") {
      return Tsv
    }
    if head.has_prefix("[") {
      return Toml
    }
    if head.before("=") is Some(key) && !key.contains(",") {
      return Toml
    }
    if head.contains(",") {
      return Csv
    }
    break
  }
  Json
}

///|
fn read_document(fmt : DataFormat, content : String) -> Document? {
  let root = match fmt {
    Json | Auto => @json.parse(content) catch { _ => return None }
    Jsonl => {
      let rows = []
      let mut invalid = 0
      for line in content.split("\n") {
        if line.is_blank() {
          continue
        }
        rows.push(@json.parse(line)) catch {
          _ => invalid += 1
        }
      }
      return Some({ root: Json::array(rows), columns: [], invalid, })
    }
    Csv => return Some(parse_delimited(content, ','))
    Tsv => return Some(parse_delimited(content, '\t'))
    Toml => parse_toml(content) catch { _ => return None }
  }
  Some({ root, columns: [], invalid: 0, })
}

///|
pub fn inspect_data(
  path : String,
  content : String,
  opts : DataOptions,
) -> String {
  let text = match content.strip_prefix("\u{feff}") {
    Some(rest) => rest.to_owned()
    None => content
  }
  let fmt = if opts.format == Auto {
    detect_format(path, text)
  } else {
    opts.format
  }
  let out = Report::new(opts)
  let doc = read_document(fmt, text)
  let size = match doc {
    Some({ root: Object(fields), .. }) => "keys:\{fields.length()}"
    Some({ root: Array(rows), .. }) => "rows:\{rows.length()}"
    Some(_) => "rows:1"
    None => "rows:0"
  }
  let invalid = match doc {
    Some(d) if d.invalid > 0 => " invalid:\{d.invalid}"
    _ => ""
  }
  let digest = @budget.short_sha256(content)
  let tokens = @budget.estimate_tokens(content)
  let metadata = " fmt:\{fmt.label()} sha256:\{digest} \{size} tok:~\{tokens}\{invalid}"
  let name = clip(
    clean(path),
    opts.max_line - "# DATA ".length() - metadata.length(),
  )
  out.line("# DATA \{name}\{metadata}")
  if out.stopped {
    return out.finish()
  }
  guard doc is Some(d) else {
    out.line("# error: invalid \{fmt.label()}")
    return out.finish()
  }
  if !opts.get_path.is_empty() {
    match lookup(d.root, opts.get_path) {
      Some(v) => out.line(clean(value_text(v)))
      None => out.line("# not found: \{clean(opts.get_path)}")
    }
  } else {
    let query = !opts.select_cols.is_empty() ||
      !opts.where_exprs.is_empty() ||
      !opts.stats_col.is_empty() ||
      opts.tail > 0
    match d.root {
      Array(_) => render_rows(out, d, opts, !query, fmt)
      Object(_) if opts.schema_only || !query =>
        render_tree(out, d.root, "", 0, opts.schema_only)
      _ if query => render_rows(out, d, opts, false, fmt)
      _ if opts.schema_only => out.line(type_name(d.root))
      _ => out.line(clean(value_text(d.root)))
    }
  }
  out.finish()
}
