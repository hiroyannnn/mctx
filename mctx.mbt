///|
pub let version : String = "0.1.1"

///|
pub fn usage_text() -> String {
  let s =
    #|mctx v0.1.1 - Token-budgeted, single-shot CLI reader for coding agents
    #|
    #|Usage:
    #|  mctx <file> [opts]       Auto-dispatch by extension (.md -> md, .json/.jsonl/.tsv/.csv/.toml -> data, else -> slice)
    #|  mctx read <file> [opts]  Same as `mctx <file>`
    #|  mctx md <file...>        [--outline] [--section Q] [--match Q] [--frontmatter]
    #|                           [--tables] [--tasks] [--links] [--no-line-numbers]
    #|                           [--max-tokens N] [--max-line N] [--if-changed HASH] [--state FILE] [--force]
    #|  mctx data <file...>      [--format auto|json|jsonl|tsv|csv|toml] [--schema]
    #|                           [--where K=V|K!=V|K~SUB] [--select A,B] [--get A.B.0]
    #|                           [--stats COL] [--limit N] [--tail N]
    #|                           [--max-tokens N] [--max-line N] [--if-changed HASH] [--state FILE] [--force]
    #|  mctx grep <pat> [paths]  [-i] [--ext .mbt,.ts] [--all] [--files]
    #|                           [--max-per-file N] [--max-tokens N] [--max-line N]
    #|  mctx slice <file> [rng]  [--no-line-numbers] [--max-tokens N] [--max-line N]
    #|                           [--if-changed HASH] [--state FILE] [--force]
    #|  mctx hash <file...>
    #|  mctx version | help
    #|
    #|Env:
    #|  MCTX_STATE   Default state file path for automatic UNCHANGED skip on repeat reads
    #|
  s
}

///|
fn default_state_path(explicit : String) -> String {
  if !explicit.is_empty() {
    return explicit
  }
  match @env.get_env_var("MCTX_STATE") {
    Some(p) => p
    None => ""
  }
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
fn parse_nonneg_int(s : String) -> Int? {
  if s.is_empty() {
    return None
  }
  let mut acc = 0
  for ch in s {
    let c = ch.to_int()
    if c < 48 || c > 57 {
      return None
    }
    if acc > 200000000 {
      return None
    }
    acc = acc * 10 + (c - 48)
  }
  Some(acc)
}

///|
fn split_csv_arg(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in s {
    if ch == ',' {
      let item = buf.to_string()
      if !item.is_empty() {
        out.push(item)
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
fn join_with(arr : Array[String], sep : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < arr.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(sep)
    }
    buf.write_string(arr[i])
  }
  buf.to_string()
}

///|
fn parse_data_format_strict(s : String) -> @data.DataFormat? {
  match ascii_lower(s) {
    "auto" => Some(@data.DataFormat::Auto)
    "json" => Some(@data.DataFormat::Json)
    "jsonl" | "ndjson" => Some(@data.DataFormat::Jsonl)
    "tsv" => Some(@data.DataFormat::Tsv)
    "csv" => Some(@data.DataFormat::Csv)
    "toml" => Some(@data.DataFormat::Toml)
    _ => None
  }
}

///|
fn data_format_tag(f : @data.DataFormat) -> String {
  match f {
    Auto => "auto"
    Json => "json"
    Jsonl => "jsonl"
    Tsv => "tsv"
    Csv => "csv"
    Toml => "toml"
  }
}

///|
fn detect_subcommand_for_path(path : String) -> String {
  let low = ascii_lower(path)
  if low.has_suffix(".md") ||
    low.has_suffix(".markdown") ||
    low.has_suffix(".mdx") {
    "md"
  } else if low.has_suffix(".json") ||
    low.has_suffix(".jsonl") ||
    low.has_suffix(".ndjson") ||
    low.has_suffix(".tsv") ||
    low.has_suffix(".csv") ||
    low.has_suffix(".toml") {
    "data"
  } else {
    "slice"
  }
}

///|
fn flag_takes_value(flag : String) -> Bool {
  match flag {
    "--section"
    | "-s"
    | "--match"
    | "-m"
    | "--max-tokens"
    | "-t"
    | "--max-line"
    | "--if-changed"
    | "--state"
    | "--format"
    | "-f"
    | "--select"
    | "-c"
    | "--where"
    | "-w"
    | "--get"
    | "-g"
    | "--stats"
    | "--limit"
    | "-n"
    | "--tail"
    | "--ext"
    | "-e"
    | "--max-per-file" => true
    _ => false
  }
}

///|
fn run_md(args : Array[String]) -> (Int, String) {
  let files : Array[String] = []
  let mut outline_only = false
  let match_queries : Array[String] = []
  let section_queries : Array[String] = []
  let mut frontmatter_only = false
  let mut tables_only = false
  let mut tasks_only = false
  let mut links_only = false
  let mut max_tokens = 1200
  let mut max_line = 240
  let mut line_numbers = true
  let mut known_hash = ""
  let mut state_path = ""
  let mut force = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    match a {
      "--outline" | "-o" => outline_only = true
      "--frontmatter" | "--fm" => frontmatter_only = true
      "--tables" => tables_only = true
      "--tasks" => tasks_only = true
      "--links" => links_only = true
      "--no-line-numbers" | "-N" => line_numbers = false
      "--force" | "-F" => force = true
      "--section" | "-s" => {
        if i + 1 >= args.length() {
          return (2, "error: --section requires a value\n")
        }
        i += 1
        let items = split_csv_arg(args[i])
        if items.is_empty() {
          return (2, "error: --section value cannot be empty\n")
        }
        for q in items {
          section_queries.push(q)
        }
      }
      "--match" | "-m" => {
        if i + 1 >= args.length() {
          return (2, "error: --match requires a value\n")
        }
        i += 1
        if args[i].is_empty() {
          return (2, "error: --match value cannot be empty\n")
        }
        match_queries.push(args[i])
      }
      "--max-tokens" | "-t" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-tokens requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_tokens = v
          None => return (2, "error: invalid --max-tokens value: \{args[i]}\n")
        }
      }
      "--max-line" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-line requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_line = v
          None => return (2, "error: invalid --max-line value: \{args[i]}\n")
        }
      }
      "--if-changed" => {
        if i + 1 >= args.length() {
          return (2, "error: --if-changed requires a hash value\n")
        }
        i += 1
        known_hash = args[i]
      }
      "--state" => {
        if i + 1 >= args.length() {
          return (2, "error: --state requires a file path\n")
        }
        i += 1
        state_path = args[i]
      }
      _ =>
        if a.has_prefix("-") {
          return (2, "error: unknown flag for md: \{a}\n")
        } else {
          files.push(a)
        }
    }
    i += 1
  }

  if files.is_empty() {
    return (2, "error: md requires at least one file path\n")
  }

  let eff_state = default_state_path(state_path)
  let store = @budget.load_state_store(eff_state)
  let sec_s = join_with(section_queries, ",")
  let mat_s = join_with(match_queries, ",")
  let query_sig = "md|o=\{outline_only}|s=\{sec_s}|m=\{mat_s}|fm=\{frontmatter_only}|tb=\{tables_only}|tk=\{tasks_only}|lk=\{links_only}|ln=\{line_numbers}|t=\{max_tokens}|ml=\{max_line}"

  let out = StringBuilder()
  let mut exit_code = 0
  let mut remaining_budget = max_tokens

  for idx = 0; idx < files.length(); idx = idx + 1 {
    let f = files[idx]
    let files_left = files.length() - idx
    let cur_budget = if max_tokens > 0 {
      let share = remaining_budget / files_left
      if share < 1 {
        1
      } else {
        share
      }
    } else {
      0
    }
    let opts : @md.MdOptions = {
      outline_only,
      match_queries,
      section_queries,
      frontmatter_only,
      tables_only,
      tasks_only,
      links_only,
      max_tokens: cur_budget,
      max_line,
      line_numbers,
    }
    match @sysfs.read_file_to_string(f) {
      None => {
        out.write_string("error: cannot read file: \{f}\n")
        exit_code = 1
      }
      Some(content) => {
        let key = @budget.make_cache_key(f, query_sig)
        let (h, unchanged) = @budget.check_or_update_hash(
          f,
          content,
          known_hash,
          store.entries,
          cache_key=key,
        )
        let rendered = if force {
          store.entries[key] = h
          @md.render_markdown(f, content, opts)
        } else {
          match unchanged {
            Some(msg) => msg
            None => @md.render_markdown(f, content, opts)
          }
        }
        out.write_string(rendered)
        if max_tokens > 0 {
          let spent = @budget.estimate_tokens(rendered)
          remaining_budget = if remaining_budget > spent {
            remaining_budget - spent
          } else {
            1
          }
        }
      }
    }
  }
  if exit_code == 0 {
    let _ = @budget.save_state_store(store)
  }
  (exit_code, out.to_string())
}

///|
fn run_data(args : Array[String]) -> (Int, String) {
  let files : Array[String] = []
  let mut format = @data.DataFormat::Auto
  let mut schema_only = false
  let select_cols : Array[String] = []
  let where_exprs : Array[String] = []
  let mut get_path = ""
  let mut stats_col = ""
  let mut limit = 50
  let mut tail = 0
  let mut max_tokens = 1200
  let mut max_line = 200
  let mut known_hash = ""
  let mut state_path = ""
  let mut force = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    match a {
      "--schema" => schema_only = true
      "--force" | "-F" => force = true
      "--format" | "-f" => {
        if i + 1 >= args.length() {
          return (2, "error: --format requires a value\n")
        }
        i += 1
        match parse_data_format_strict(args[i]) {
          Some(f) => format = f
          None => return (2, "error: invalid --format value: \{args[i]}\n")
        }
      }
      "--select" | "-c" => {
        if i + 1 >= args.length() {
          return (2, "error: --select requires column names\n")
        }
        i += 1
        let cols = split_csv_arg(args[i])
        if cols.is_empty() {
          return (2, "error: --select value cannot be empty\n")
        }
        for col in cols {
          select_cols.push(col)
        }
      }
      "--where" | "-w" => {
        if i + 1 >= args.length() {
          return (
            2, "error: --where requires an expression (k=v, k!=v, k~sub)\n",
          )
        }
        i += 1
        if args[i].is_empty() {
          return (2, "error: --where expression cannot be empty\n")
        }
        where_exprs.push(args[i])
      }
      "--get" | "-g" => {
        if i + 1 >= args.length() {
          return (2, "error: --get requires a dot path\n")
        }
        i += 1
        if args[i].is_empty() {
          return (2, "error: --get path cannot be empty\n")
        }
        get_path = args[i]
      }
      "--stats" => {
        if i + 1 >= args.length() {
          return (2, "error: --stats requires a column name\n")
        }
        i += 1
        if args[i].is_empty() {
          return (2, "error: --stats column cannot be empty\n")
        }
        stats_col = args[i]
      }
      "--limit" | "-n" => {
        if i + 1 >= args.length() {
          return (2, "error: --limit requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => limit = v
          None => return (2, "error: invalid --limit value: \{args[i]}\n")
        }
      }
      "--tail" => {
        if i + 1 >= args.length() {
          return (2, "error: --tail requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => tail = v
          None => return (2, "error: invalid --tail value: \{args[i]}\n")
        }
      }
      "--max-tokens" | "-t" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-tokens requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_tokens = v
          None => return (2, "error: invalid --max-tokens value: \{args[i]}\n")
        }
      }
      "--max-line" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-line requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_line = v
          None => return (2, "error: invalid --max-line value: \{args[i]}\n")
        }
      }
      "--if-changed" => {
        if i + 1 >= args.length() {
          return (2, "error: --if-changed requires a hash value\n")
        }
        i += 1
        known_hash = args[i]
      }
      "--state" => {
        if i + 1 >= args.length() {
          return (2, "error: --state requires a file path\n")
        }
        i += 1
        state_path = args[i]
      }
      _ =>
        if a.has_prefix("-") {
          return (2, "error: unknown flag for data: \{a}\n")
        } else {
          files.push(a)
        }
    }
    i += 1
  }

  if files.is_empty() {
    return (2, "error: data requires a file path\n")
  }

  let eff_state = default_state_path(state_path)
  let store = @budget.load_state_store(eff_state)
  let sel_s = join_with(select_cols, ",")
  let wh_s = join_with(where_exprs, "&")
  let fmt_s = data_format_tag(format)
  let query_sig = "data|fmt=\{fmt_s}|sc=\{schema_only}|sel=\{sel_s}|wh=\{wh_s}|get=\{get_path}|st=\{stats_col}|lim=\{limit}|tail=\{tail}|t=\{max_tokens}|ml=\{max_line}"

  let out = StringBuilder()
  let mut exit_code = 0
  let mut remaining_budget = max_tokens

  for idx = 0; idx < files.length(); idx = idx + 1 {
    let f = files[idx]
    let files_left = files.length() - idx
    let cur_budget = if max_tokens > 0 {
      let share = remaining_budget / files_left
      if share < 1 {
        1
      } else {
        share
      }
    } else {
      0
    }
    let opts : @data.DataOptions = {
      format,
      schema_only,
      select_cols,
      where_exprs,
      get_path,
      stats_col,
      limit,
      tail,
      max_tokens: cur_budget,
      max_line,
    }
    match @sysfs.read_file_to_string(f) {
      None => {
        out.write_string("error: cannot read file: \{f}\n")
        exit_code = 1
      }
      Some(content) => {
        let key = @budget.make_cache_key(f, query_sig)
        let (h, unchanged) = @budget.check_or_update_hash(
          f,
          content,
          known_hash,
          store.entries,
          cache_key=key,
        )
        let rendered = if force {
          store.entries[key] = h
          @data.inspect_data(f, content, opts)
        } else {
          match unchanged {
            Some(msg) => msg
            None => @data.inspect_data(f, content, opts)
          }
        }
        out.write_string(rendered)
        if max_tokens > 0 {
          let spent = @budget.estimate_tokens(rendered)
          remaining_budget = if remaining_budget > spent {
            remaining_budget - spent
          } else {
            1
          }
        }
      }
    }
  }
  if exit_code == 0 {
    let _ = @budget.save_state_store(store)
  }
  (exit_code, out.to_string())
}

///|
fn normalize_ext_arg(raw : String) -> String {
  if raw.has_prefix("*.") {
    let chars = raw.to_array()
    let b = StringBuilder()
    for k = 1; k < chars.length(); k = k + 1 {
      b.write_char(chars[k])
    }
    b.to_string()
  } else {
    raw
  }
}

///|
fn run_grep(args : Array[String]) -> (Int, String) {
  let positional : Array[String] = []
  let mut ignore_case = false
  let extensions : Array[String] = []
  let mut include_all = false
  let mut max_per_file = 12
  let mut max_tokens = 1200
  let mut max_line = 160
  let mut files_only = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    match a {
      "-h" | "--help" => return (0, usage_text())
      "-i" | "--ignore-case" => ignore_case = true
      "--all" => include_all = true
      "--files" | "-l" => files_only = true
      "--ext" | "-e" | "--include" | "--glob" => {
        if i + 1 >= args.length() {
          return (2, "error: --ext requires comma-separated extensions\n")
        }
        i += 1
        for ext in split_csv_arg(args[i]) {
          extensions.push(normalize_ext_arg(ext))
        }
      }
      "--max-per-file" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-per-file requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_per_file = v
          None =>
            return (2, "error: invalid --max-per-file value: \{args[i]}\n")
        }
      }
      "--max-tokens" | "-t" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-tokens requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_tokens = v
          None => return (2, "error: invalid --max-tokens value: \{args[i]}\n")
        }
      }
      "--max-line" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-line requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_line = v
          None => return (2, "error: invalid --max-line value: \{args[i]}\n")
        }
      }
      _ =>
        if a.has_prefix("--include=") ||
          a.has_prefix("--glob=") ||
          a.has_prefix("--ext=") {
          let chars = a.to_array()
          let mut eq = -1
          for k = 0; k < chars.length(); k = k + 1 {
            if chars[k] == '=' {
              eq = k
              break
            }
          }
          if eq >= 0 && eq + 1 < chars.length() {
            let vb = StringBuilder()
            for k = eq + 1; k < chars.length(); k = k + 1 {
              vb.write_char(chars[k])
            }
            for ext in split_csv_arg(vb.to_string()) {
              extensions.push(normalize_ext_arg(ext))
            }
          } else {
            return (2, "error: empty extension filter: \{a}\n")
          }
        } else if a.has_prefix("-") {
          return (2, "error: unknown flag for grep: \{a}\n")
        } else {
          positional.push(a)
        }
    }
    i += 1
  }

  if positional.is_empty() {
    return (2, "error: grep requires a pattern\n")
  }
  let pattern = positional[0]
  let paths : Array[String] = []
  for j = 1; j < positional.length(); j = j + 1 {
    let p = positional[j]
    if !@sysfs.path_exists(p) {
      return (1, "error: path does not exist: \{p}\n")
    }
    paths.push(p)
  }
  let opts : @search.GrepOptions = {
    ignore_case,
    extensions,
    include_all,
    max_per_file,
    max_tokens,
    max_line,
    files_only,
  }
  (0, @search.grep_paths(pattern, paths, opts))
}

///|
fn run_slice(args : Array[String]) -> (Int, String) {
  let positional : Array[String] = []
  let mut max_tokens = 1200
  let mut max_line = 240
  let mut line_numbers = true
  let mut known_hash = ""
  let mut state_path = ""
  let mut force = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    match a {
      "--no-line-numbers" | "-N" => line_numbers = false
      "--force" | "-F" => force = true
      "--max-tokens" | "-t" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-tokens requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_tokens = v
          None => return (2, "error: invalid --max-tokens value: \{args[i]}\n")
        }
      }
      "--max-line" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-line requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_line = v
          None => return (2, "error: invalid --max-line value: \{args[i]}\n")
        }
      }
      "--if-changed" => {
        if i + 1 >= args.length() {
          return (2, "error: --if-changed requires a hash value\n")
        }
        i += 1
        known_hash = args[i]
      }
      "--state" => {
        if i + 1 >= args.length() {
          return (2, "error: --state requires a file path\n")
        }
        i += 1
        state_path = args[i]
      }
      _ =>
        if a.has_prefix("-") {
          return (2, "error: unknown flag for slice: \{a}\n")
        } else {
          positional.push(a)
        }
    }
    i += 1
  }

  if positional.is_empty() {
    return (2, "error: slice requires a file path\n")
  }
  if positional.length() > 2 {
    return (2, "error: slice accepts at most <file> [ranges]\n")
  }
  let path = positional[0]
  let range_spec = if positional.length() == 2 { positional[1] } else { "" }
  let ranges = match @search.parse_ranges_strict(range_spec) {
    Some(rs) => rs
    None => return (2, "error: invalid line range: \{range_spec}\n")
  }

  match @sysfs.read_file_to_string(path) {
    None => (1, "error: cannot read file: \{path}\n")
    Some(content) => {
      let eff_state = default_state_path(state_path)
      let store = @budget.load_state_store(eff_state)
      let query_sig = "slice|rng=\{range_spec}|ln=\{line_numbers}|t=\{max_tokens}|ml=\{max_line}"
      let key = @budget.make_cache_key(path, query_sig)
      let (h, unchanged) = @budget.check_or_update_hash(
        path,
        content,
        known_hash,
        store.entries,
        cache_key=key,
      )
      if force {
        store.entries[key] = h
      }
      let _ = @budget.save_state_store(store)
      if !force {
        match unchanged {
          Some(msg) => return (0, msg)
          None => ()
        }
      }
      let opts : @search.SliceOptions = {
        ranges,
        max_tokens,
        max_line,
        line_numbers,
      }
      (0, @search.slice_content(path, content, opts))
    }
  }
}

///|
fn run_read_auto(args : Array[String]) -> (Int, String) {
  if args.is_empty() {
    return (2, "error: read requires a file path\n")
  }
  // Find first positional file path, skipping values belonging to flags
  let mut first_path = ""
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a.has_prefix("-") {
      if flag_takes_value(a) {
        i += 2
      } else {
        i += 1
      }
    } else {
      first_path = a
      break
    }
  }
  if first_path.is_empty() {
    return (2, "error: read requires a file path\n")
  }
  match detect_subcommand_for_path(first_path) {
    "md" => run_md(args)
    "data" => run_data(args)
    _ => run_slice(args)
  }
}

///|
fn run_hash(args : Array[String]) -> (Int, String) {
  if args.is_empty() {
    return (2, "error: hash requires at least one file path\n")
  }
  let out = StringBuilder()
  let mut code = 0
  for f in args {
    match @sysfs.read_file_to_bytes(f) {
      None => {
        out.write_string("error: cannot read file: \{f}\n")
        code = 1
      }
      Some(bytes) => {
        // Hash raw bytes directly so binary files match `shasum -a 256`
        let h = @budget.short_sha256_bytes(bytes)
        let text = @sysfs.decode_utf8_lossy(bytes)
        let lines = @budget.split_lines(text).length()
        let tok = @budget.estimate_tokens(text)
        out.write_string(
          "\{h}\tbytes:\{bytes.length()}\tlines:\{lines}\ttok:~\{tok}\t\{f}\n",
        )
      }
    }
  }
  (code, out.to_string())
}

///|
/// Execute CLI with `args` (excluding argv[0] program name).
/// Returns `(exit_code, output_text)`.
pub fn run_cli(args : Array[String]) -> (Int, String) {
  if args.is_empty() {
    return (0, usage_text())
  }
  let cmd = args[0]
  let rest : Array[String] = []
  for i = 1; i < args.length(); i = i + 1 {
    rest.push(args[i])
  }
  match cmd {
    "md" => run_md(rest)
    "data" => run_data(rest)
    "grep" => run_grep(rest)
    "slice" => run_slice(rest)
    "read" => run_read_auto(rest)
    "hash" => run_hash(rest)
    "version" | "--version" | "-V" => (0, "mctx \{version}\n")
    "help" | "--help" | "-h" => (0, usage_text())
    _ =>
      if @sysfs.is_file(cmd) {
        run_read_auto(args)
      } else {
        (2, "error: unknown subcommand '\{cmd}'\n\n" + usage_text())
      }
  }
}
